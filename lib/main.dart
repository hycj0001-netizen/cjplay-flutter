import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_info.dart';
import 'core/platform_info.dart';
import 'core/store_scope.dart';
import 'core/theme.dart';
import 'services/chaquopy_py_host.dart';
import 'services/config_fetcher.dart';
import 'services/custom_fonts.dart';
import 'services/data_locale.dart';
import 'services/ios_file_selector.dart';
import 'services/ios_cat_host.dart';
import 'services/ios_jar_host.dart';
import 'services/ios_jvm_runtime.dart';
import 'services/ios_python_runtime.dart';
import 'services/jar_address.dart';
import 'services/local_script_store.dart'
    show appDataRoot, dataRootPlacementProblem;
import 'services/network_settings.dart';
import 'services/node_channel.dart';
import 'services/script_runtime.dart';
import 'services/runtime_paths.dart';
import 'services/short_drama_startup.dart';
import 'services/spider_session.dart';
import 'services/store.dart';
import 'services/tvbox_controller.dart'
    show tvboxAutostartKey, tvboxController;
import 'services/ui_locale.dart';
import 'services/widgets/widget_models.dart';
import 'services/widgets/widget_runtime.dart';
import 'ui/shell.dart';
import 'ui/widgets/focus_ring.dart';
import 'ui/widgets/update_dialog.dart' show showUpdateDialog;
import 'services/app_update.dart' show AppUpdateChecker;

/// 隐藏状态栏用沉浸式（状态栏与导航栏收起，从边缘划出可临时显示）；
/// 关闭时回到 edge-to-edge，系统栏重新可见且内容仍然铺到屏幕边缘。
/// 抽成纯映射是为了让测试不依赖平台通道。
SystemUiMode statusBarModeFor(bool hide) => hide
    ? SystemUiMode.immersiveSticky
    : SystemUiMode.edgeToEdge;

typedef StatusBarApplier = Future<void> Function(bool hide);

/// Android 上把「隐藏状态栏」写进系统 UI；Windows 自绘无边框窗口没有系统
/// 状态栏，调用也没有意义，直接跳过。
Future<void> applyStatusBarPreference(bool hide) async {
  if (!Platform.isAndroid) return;
  await SystemChrome.setEnabledSystemUIMode(statusBarModeFor(hide));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // [cjplay fork] iOS：官方 file_selector_ios 拒绝只带 extensions 的 XTypeGroup，
  // LaiCuiBa 的导入按钮因此弹不出文件浏览器。换成补 UTI 的包装实现。
  installCjplayIosFileSelector();
  // iOS 诊断：Widget 构建期异常时在屏上显示原因（默认 release 是灰屏），
  // 避免“卡在启动图/灰屏却看不到任何信息”。
  if (detectLcbPlatform() == LcbPlatform.ios) {
    ErrorWidget.builder = (details) => Directionality(
          textDirection: TextDirection.ltr,
          child: ColoredBox(
            color: const Color(0xFFFFF4F4),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Text(
                'cjplay UI 错误\n${details.exceptionAsString()}',
                style: const TextStyle(color: Color(0xFFB00020), fontSize: 12),
              ),
            ),
          ),
        );
  }
  try {
    await _bootstrap();
  } catch (error, stack) {
    debugPrint('cjplay: boot failed: $error\n$stack');
    // 初始化失败也要把原因画到屏上，而不是停在 LaunchScreen。
    try {
      runApp(BootFailureApp(
        error: '$error',
        stack: stack.toString().split('\n').take(20).join('\n'),
      ));
    } catch (fallbackError) {
      debugPrint('cjplay: BootFailureApp failed: $fallbackError');
    }
  }
}

Future<void> _bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  // window_manager is desktop-only; calling it on Android/iOS throws
  // MissingPluginException before the first frame. Only the desktop platforms
  // that actually register its MethodChannel may initialise it
  // ([cjplay fork] iOS port: the old `!Platform.isAndroid` guard let iOS in).
  if (detectLcbPlatform().windowManagement) {
    await windowManager.ensureInitialized();
  }

  // Initialise the libmpv backend shipped by media_kit_libs_video. No external
  // libmpv is passed, so the plugin's own stable build is used.
  MediaKit.ensureInitialized();

  // Load persisted state before the first frame so the pages open populated.
  final store = await AppStore.load();
  NetworkSettings.apply(store.settings);
  DataLocale.apply(store.settings);
  // 界面语言表在首帧前加载；切到非简体时才读资源，zh 用户零成本。
  await UiLocale.load(store.settings.uiLanguage);
  await applyStatusBarPreference(store.settings.hideStatusBar);

  // 原版「自定义字体」：把用户导入并选中的字体在首帧前加载进引擎。字体只在本机，
  // 文件丢了就当没选，回退系统字体，不让启动失败。
  var initialFontFamily = '';
  final wanted = store.settings.customFontFamily;
  if (wanted.trim().isNotEmpty) {
    for (final font in store.customFonts) {
      if (font.family != wanted) continue;
      try {
        await CustomFonts().load(font);
        initialFontFamily = font.family;
      } on Object {
        // 文件丢失 / 损坏：静默回退，字体索引里那条留给设置页删。
      }
      break;
    }
  }

  // Wire the catvod runtime when node.exe + cat_host.js are present, so search
  // and detail reach the real source. Absent binaries leave nothing to answer
  // spider requests, and the pages report that instead of showing samples.
  final sep = Platform.pathSeparator;
  // Android has neither APPDATA nor a meaningful resolvedExecutable. Use the
  // app's own files dir for caches there; desktop keeps its known layout.
  final dataRoot = appDataRoot();
  // 数据根落在应用私有目录之外时先报出来：debug 下直接断言，release 只留日志
  // ——这里报错也不能让壳应用起不来，退一步仍按算出的路径继续。
  final placementProblem = dataRootPlacementProblem(
    isAndroid: Platform.isAndroid,
    dataRoot: dataRoot,
    currentDirectory: Directory.current.path,
    systemTemp: Directory.systemTemp.path,
  );
  if (placementProblem != null) {
    debugPrint('LcbDataRoot: $placementProblem');
  }
  assert(placementProblem == null, placementProblem);
  final executableDir = Platform.isAndroid
      ? dataRoot
      : File(Platform.resolvedExecutable).parent.path;

  final runtime = RuntimePaths.resolve(executableDir: executableDir);
  if (Platform.isAndroid) {
    // The Node host runs inside the app via JNI on Android; SpiderSession only
    // needs the CatControl seam. Whether libnode.so is installed is checked on
    // first use (state()), so an uninstalled runtime shows an honest message.
    store.spider = SpiderSession(
      nodePath: '',
      hostScript: '',
      bundleRoot: Directory('$dataRoot${sep}cat'),
      hostFactory: () => AndroidCatHost(),
    );
    debugPrint('LcbSpider: android in-process host');
  } else if (runtime != null && runtime.available) {
    store.spider = SpiderSession(
      nodePath: runtime.node,
      hostScript: runtime.hostScript,
      bundleRoot: Directory('$dataRoot${sep}cat'),
    );
    debugPrint('LcbSpider: runtime ready (${runtime.node})');
  } else if (Platform.isIOS) {
    // [cjplay fork] iOS：猫源走内嵌 NodeMobile（与 TVBox `.js` 站点共用同一个
    // Node 进程；ios_node_bridge.js 一并 require cat_host.js）。首次用到才启动。
    store.spider = SpiderSession(
      nodePath: '',
      hostScript: '',
      bundleRoot: Directory('$dataRoot${sep}cat'),
      hostFactory: () => IosCatHost(jsDataDir: '$dataRoot${sep}jssrc'),
    );
    debugPrint('LcbSpider: ios in-process NodeMobile host');
  } else {
    debugPrint('LcbSpider: runtime absent, spider features unavailable');
  }

  // The TVBox script runtimes: CPython serves `.py` sites, Node serves `.js`
  // sites. Either can be missing without disabling the other. Sources pulled
  // from a config are fetched once and kept under `pysrc/`.
  //
  // On desktop a `csp_*` jar site is served by the TVBox compat guest's RPC
  // host; Android keeps its in-process Chaquopy Python host only (no bundled
  // GPL QuickJS / jar runtime in this MIT build).
  final pyPaths = PyRuntimePaths.resolve(executableDir: executableDir);
  final jsAvailable = runtime != null && runtime.jsAvailable;
  // [cjplay fork] iOS 用进程内 CPython（Dart FFI），无需桌面 python.exe。
  final pyReady = Platform.isAndroid || Platform.isIOS || pyPaths.available;
  if (pyReady || jsAvailable) {
    store.scripts = ScriptRuntime(
      pythonPath: pyPaths.python,
      hostScript: pyPaths.hostScript,
      cacheDir: Directory('$dataRoot${sep}pysrc'),
      nodePath: jsAvailable ? runtime.node : null,
      jsHostScript: jsAvailable ? runtime.jsSiteHost : null,
      // [cjplay fork] iOS 的 Node 宿主也常驻进程内（NodeMobile），数据目录照样给。
      jsDataDir: (jsAvailable || Platform.isIOS) ? '$dataRoot${sep}jssrc' : null,
      hostFactory: Platform.isAndroid
          ? (kind) => kind == 'py' ? ChaquopyPyHost() : null
          : Platform.isIOS
              ? (kind) => kind == 'py'
                  ? IosPyHost()
                  : kind == 'jar' && IosJvmRuntime.available
                  ? IosJarHost()
                  : null
              : (kind) => kind == 'jar' ? tvboxController.host.jarHost() : null,
      // Android's factory only answers `py`; without this, supportsJar reads
      // the non-null factory as "jar works here" and the failure surfaces as
      // a missing runtime after the user has already picked the site.
      // jar 站点需要 TVBox 兼容环境（桌面模拟器）/Android 原生——iOS 没有。
      // [cjplay fork] iOS：只有 Runner 链接并导出内嵌 JVM（AppleRuntime）的构建
      // 才开放 csp_* JAR 站点；尚未装配原生运行时则维持「本版不含 jar 运行时」。
      jarAvailable: Platform.isIOS
          ? IosJvmRuntime.available
          : !Platform.isAndroid,
      // Resolve the current `spider` from the subscription at use time: the
      // stored snapshot is taken at import/check and goes stale when the
      // author moves the jar. Both platforms share this one resolver. The
      // refresh is best-effort and time-boxed: an unreachable subscription must
      // not hold a source open for the full config timeout.
      spiderResolver: (source) async {
        final url = source.url.trim();
        final lower = url.toLowerCase();
        if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
          return null;
        }
        try {
          final fetched = await fetchConfig(
            url,
            timeout: const Duration(seconds: 4),
          ).timeout(const Duration(seconds: 8));
          var spider = fetched.spider.trim();
          if (spider.isEmpty) return null;
          // Relative jar addresses resolve against the subscription, matching
          // how import freezes them for a config file. Malformed declarations
          // are treated as a failed refresh so the snapshot stays usable.
          final parsed = JarAddress.tryParse(spider);
          if (parsed == null) return null;
          if (parsed.isRelative) {
            spider = parsed.resolveAgainstUrl(url).toAddress();
          }
          return spider;
        } on Object {
          return null;
        }
      },
    );
    debugPrint(
      'LcbScript: python=$pyReady js=$jsAvailable',
    );
  } else {
    debugPrint('LcbScript: runtime absent, TVBox sources unavailable');
  }

  // CapyPlayer / Forward 组件宿主，跟 js 站点共用 node.exe 但要自己的桥。
  if (runtime != null && runtime.widgetAvailable) {
    store.widgets = WidgetRuntime(
      nodePath: runtime.node,
      hostScript: runtime.widgetHost,
      tmdbApiKey: store.settings.tmdbApiKey,
    );
    await store.widgets!.applyProxy(
      WidgetProxy.fromJson(store.settings.widgetProxy),
    );
  }

  const options = WindowOptions(
    size: Size(1360, 860),
    minimumSize: Size(1040, 640),
    center: true,
    title: LcbAppInfo.name,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );

  if (detectLcbPlatform().windowManagement) {
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // 1.1.9「每次启动后台检查，发现更新后显示红点」。一次性静默检查，不是
  // 常驻后台服务；运行时已就绪，fire-and-forget 不阻塞首帧。
  unawaited(checkShortDramaOnStartup(store));

  runApp(LcbApp(store: store, initialFontFamily: initialFontFamily));
}

class LcbApp extends StatefulWidget {
  const LcbApp({
    super.key,
    required this.store,
    this.statusBarApplier,
    this.initialFontFamily = '',
    this.platformBrightness,
  });

  final AppStore store;

  /// Injection point for tests: production applies the Android platform mode,
  /// widget tests observe the requested `hide` value instead of the channel.
  final StatusBarApplier? statusBarApplier;

  /// 启动时已由 FontLoader 加载好的字体族名；空则用系统字体。设置页切换字体
  /// 后由 [_onStoreChanged] 即时加载并更新。
  final String initialFontFamily;

  /// 测试注入的平台亮度；生产留空走系统值，用于「跟随系统」外观模式。
  final Brightness? platformBrightness;

  @override
  State<LcbApp> createState() => _LcbAppState();
}

class _LcbAppState extends State<LcbApp> with WidgetsBindingObserver {
  late double _fontScale;
  late String _fontFamily;
  late bool _hideStatusBar;
  late int _accent;
  late String _themeMode;
  late String _tvMode;
  late Brightness _platformBrightness;
  Timer? _updateTimer;
  Timer? _tvboxAutostartTimer;

  // This State owns MaterialApp, so its own context sits ABOVE the Navigator.
  // A dialog must be shown with a context from inside the Navigator subtree.
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _fontScale = widget.store.settings.fontScale;
    _fontFamily = widget.initialFontFamily;
    _hideStatusBar = widget.store.settings.hideStatusBar;
    // 强调色与外观模式是全局色板，启动时先落到 LcbColors，构造首帧 ThemeData 前就绪。
    _accent = widget.store.settings.customAccent;
    _themeMode = widget.store.settings.themeMode;
    _tvMode = widget.store.settings.tvMode;
    _platformBrightness =
        widget.platformBrightness ?? WidgetsBinding.instance.platformDispatcher.platformBrightness;
    LcbColors.applyTheme(
      themeMode: _themeMode,
      platformBrightness: _platformBrightness,
      accent: _accent,
    );
    applyTvMode(_tvMode);
    widget.store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addObserver(this);
    // 原版启动时检查更新并弹窗。延迟到首帧后，避免拖慢启动；widget test
    // 通常在几十毫秒内结束，dispose 会取消这个 timer，不会打网络。
    _updateTimer = Timer(const Duration(seconds: 2), _startupUpdateCheck);
    // TVBox 兼容环境按「自动启动」偏好静默拉起。比更新检查再晚一点，
    // 让首帧与设置页先就绪；仅桌面端（Android 原生支持 TVBox，不走环境）。
    if (detectLcbPlatform().windowManagement) {
      _tvboxAutostartTimer = Timer(
        const Duration(seconds: 4),
        _startupTvBoxAutostart,
      );
    }
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _tvboxAutostartTimer?.cancel();
    widget.store.removeListener(_onStoreChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 「跟随系统」模式必须响应系统深浅色变化，否则切换系统主题后界面不更新。
  @override
  void didChangePlatformBrightness() {
    if (widget.platformBrightness != null || !mounted) return;
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (brightness == _platformBrightness) return;
    setState(() => _platformBrightness = brightness);
  }

  Future<void> _startupUpdateCheck() async {
    if (!mounted) return;
    final settings = widget.store.settings;
    if (!settings.autoCheckUpdate) return;
    final result = await AppUpdateChecker().check();
    if (!mounted || !result.hasUpdate) return;
    if (settings.skippedUpdateVersion == result.release!.version) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null || !navigator.mounted) return;
    await showUpdateDialog(
      navigator.context,
      result,
      skippedVersion: settings.skippedUpdateVersion,
      onSkip: (version) async {
        await widget.store.updateSettings(
          widget.store.settings.copyWith(skippedUpdateVersion: version),
        );
      },
    );
  }

  /// 静默自动启动 TVBox 兼容环境。偏好默认开启；未安装插件、已在运行
  /// 或启动失败都由控制器吞掉，绝不弹窗打断用户。
  Future<void> _startupTvBoxAutostart() async {
    if (!mounted) return;
    final enabled =
        widget.store.settings.extra[tvboxAutostartKey] as bool? ?? true;
    await tvboxController.autostartIfEnabled(enabled: enabled);
  }

  /// Only a font-scale change needs a new ThemeData; rebuilding for every
  /// store notification (playback clock, favourites...) would rebuild the
  /// whole app for nothing.
  void _onStoreChanged() {
    // UA / 代理 / 资料语言没有 UI 反馈，但下一次请求就该用新值，不能等重启。
    NetworkSettings.apply(widget.store.settings);
    DataLocale.apply(widget.store.settings);
    final wantedLocale = widget.store.settings.uiLanguage;
    if (wantedLocale != UiLocale.currentCode) {
      unawaited(UiLocale.load(wantedLocale));
    }
    final hideStatusBar = widget.store.settings.hideStatusBar;
    if (hideStatusBar != _hideStatusBar) {
      _hideStatusBar = hideStatusBar;
      unawaited(
        (widget.statusBarApplier ?? applyStatusBarPreference)(hideStatusBar),
      );
    }
    final scale = widget.store.settings.fontScale;
    final wantedFont = widget.store.settings.customFontFamily;
    final accent = widget.store.settings.customAccent;
    final themeMode = widget.store.settings.themeMode;
    final tvMode = widget.store.settings.tvMode;
    // 强调色/外观模式与字体一样需要新 ThemeData：色板是运行时 getter，
    // ColorScheme 只在 buildBclTheme 里生成一次，切换时必须重建整棵 MaterialApp。
    final accentChanged = accent != _accent;
    final themeModeChanged = themeMode != _themeMode;
    final tvModeChanged = tvMode != _tvMode;
    if (accentChanged || themeModeChanged) {
      _accent = accent;
      _themeMode = themeMode;
    }
    // 电视模式改的是全局焦点框策略，apply 后随本次（或下次）重建生效。
    if (tvModeChanged) {
      _tvMode = tvMode;
      applyTvMode(tvMode);
    }
    if (scale == _fontScale &&
        wantedFont == _fontFamily &&
        !accentChanged &&
        !themeModeChanged &&
        !tvModeChanged) {
      return;
    }
    // 选中的字体已在设置页加载过，这里只切换 theme 指向它；清空则回系统字体。
    if (mounted) {
      setState(() {
        _fontScale = scale;
        _fontFamily = wantedFont;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: widget.store,
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: LcbAppInfo.name,
        debugShowCheckedModeBanner: false,
        theme: buildBclTheme(
          fontScale: _fontScale,
          fontFamily: _fontFamily,
          accent: _accent,
          themeMode: _themeMode,
          platformBrightness: _platformBrightness,
        ),
        // Windows 的 AXTree 桥在热重启/视频输出尺寸变化时会对已移除的语义节点
        // 反复报错。这个客户端没有读屏语义需求，整个 Navigator（含对话框）都
        // 不进语义树；播放页自己也包了一层，双保险。
        builder: (context, child) =>
            ExcludeSemantics(child: child ?? const SizedBox.shrink()),
        home: const Shell(),
      ),
    );
  }
}

/// cjplay 启动诊断壳：初始化抛错时显示异常与堆栈（iOS 首次移植排查用）。
class BootFailureApp extends StatelessWidget {
  const BootFailureApp({super.key, required this.error, required this.stack});

  final String error;
  final String stack;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'cjplay 启动失败',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SelectableText(error, style: const TextStyle(fontSize: 14)),
                const SizedBox(height: 12),
                SelectableText(
                  stack,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
