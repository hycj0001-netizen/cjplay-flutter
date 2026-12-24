import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/tvbox_controller.dart'
    show TvBoxController, tvboxAutostartKey;
import 'package:lai_cui_ba/services/tvbox_host.dart';
import 'package:lai_cui_ba/ui/page_header.dart' show LcbPageHeaderScope;
import 'package:lai_cui_ba/ui/pages/settings_page.dart' show SettingsPage;
import 'package:lai_cui_ba/ui/widgets/third_party_env.dart';

void main() {
  // tvboxStatus 是全局单例，测试间必须重置，避免上一例的状态泄漏。
  setUp(() => tvboxStatus.value = null);
  tearDown(() => tvboxStatus.value = null);

  Future<AppStore> pumpPage(
    WidgetTester tester, {
    bool openDetail = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('第三方环境插件配置'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('第三方环境插件配置'));
    await tester.pumpAndSettle();
    if (openDetail) {
      await tester.tap(find.text('TVBox 兼容环境'));
      await tester.pumpAndSettle();
    }
    return store;
  }

  testWidgets('设置页打开即探测状态，不必先进详情页再返回', (tester) async {
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // setUp 把全局状态清成 null（未探测）；只打开前两页，不进详情页。
    expect(tvboxStatus.value, isNull);
    await pumpPage(tester, openDetail: false);
    // 设置页初始化就该同步探测，不能再等详情页 refresh 才有状态。
    expect(tvboxStatus.value, isNotNull);
  });

  testWidgets('设置首页与中间入口页都显示真实插件安装态', (tester) async {
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpPage(tester, openDetail: false);
    tvboxStatus.value = const TvBoxStatus(
      phase: TvBoxPhase.running,
      version: '1.0.0',
    );
    await tester.pumpAndSettle();
    // 中间入口卡按插件安装态显示，而不是运行态或占位符。
    expect(find.text('已安装'), findsOneWidget);
    expect(find.text('--'), findsNothing);

    // 首页设置卡同样跟随真实状态刷新。
    final header = LcbPageHeaderScope.of(tester.element(find.byType(SettingsPage)));
    header.goBack();
    await tester.pumpAndSettle();
    // 设置根页按安卓原版分组后，这一行又在首屏之外：先滚进去再断言。
    await tester.scrollUntilVisible(
      find.text('第三方环境插件配置'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('已安装'), findsOneWidget);

    tvboxStatus.value = const TvBoxStatus(phase: TvBoxPhase.notInstalled);
    await tester.pumpAndSettle();
    expect(find.text('未安装'), findsOneWidget);
  });

  testWidgets('未安装时只留安装入口，死操作全部隐藏', (tester) async {
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpPage(tester);
    // 显式钉死未安装态：探测依赖测试机文件系统，不可作为门控测试前提。
    tvboxStatus.value = const TvBoxStatus(phase: TvBoxPhase.notInstalled);
    await tester.pumpAndSettle();

    // 插件行显示「未安装」，安装入口保留。
    expect(find.text('TVBox 环境插件'), findsOneWidget);
    expect(find.text('从文件安装环境插件'), findsOneWidget);
    // 没装插件时这些操作全是死操作，不应出现。
    expect(find.text('自动启动 TVBox 兼容环境'), findsNothing);
    expect(find.text('兼容环境状态'), findsNothing);
    expect(find.text('打开源配置窗口'), findsNothing);
    expect(find.text('停止 TVBox 兼容环境'), findsNothing);
    expect(find.text('卸载环境插件'), findsNothing);
  });

  testWidgets('已安装时开关与操作行出现，开关保存真实偏好', (tester) async {
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await pumpPage(tester);
    // 测试机上没有真实插件，refresh 会探测成未安装；手动切到已安装态，
    // 让 ValueListenableBuilder 重建出操作行。
    tvboxStatus.value = const TvBoxStatus(
      phase: TvBoxPhase.installed,
      version: '1.0.0',
    );
    await tester.pumpAndSettle();

    expect(find.text('自动启动 TVBox 兼容环境'), findsOneWidget);
    expect(find.text('兼容环境状态'), findsOneWidget);
    expect(find.text('打开源配置窗口'), findsOneWidget);
    // 装了但没启动：没有环境在跑，停止行是死操作，不应出现。
    expect(find.text('停止 TVBox 兼容环境'), findsNothing);
    expect(find.text('卸载环境插件'), findsOneWidget);

    final autoRow = find.ancestor(
      of: find.text('自动启动 TVBox 兼容环境'),
      matching: find.bySubtype<GestureDetector>(),
    );
    await tester.tap(autoRow.first);
    await tester.pumpAndSettle();
    expect(store.settings.extra[tvboxAutostartKey], isFalse);

    // 切到运行中：开窗行保留，停止行才出现。
    tvboxStatus.value = const TvBoxStatus(
      phase: TvBoxPhase.running,
      version: '1.0.0',
    );
    await tester.pumpAndSettle();
    expect(find.text('打开源配置窗口'), findsOneWidget);
    expect(find.text('停止 TVBox 兼容环境'), findsOneWidget);
  });

  testWidgets('安装期间出现取消行，点了走协作式取消', (tester) async {
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final host = _CancelHost();
    final controller = TvBoxController(
      host: host,
      zipOpener: () async => 'fake.zip',
    );
    final messages = <String>[];
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TvBoxEnvRows(
                onMessage: messages.add,
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 没在安装时不该有取消行——那是无处可点的死操作。
    expect(find.text(tvboxCancelInstall), findsNothing);

    await tester.tap(find.text(tvboxInstallTitle));
    await tester.pump();
    await tester.pump();
    expect(find.text(tvboxCancelInstall), findsOneWidget);
    expect(find.text('正在解压 1/100…'), findsOneWidget);

    await tester.tap(find.text(tvboxCancelInstall));
    await tester.pump();
    // 取消信号已发出，等 worker 自己收尾；期间文案被钉住，不被进度覆盖。
    expect(host.cancelRequests, 1);
    expect(find.text('正在取消安装…'), findsOneWidget);
    expect(find.text('正在释放在用文件…'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(messages, ['已取消安装']);
    expect(find.text(tvboxCancelInstall), findsNothing);
    expect(find.text('安装中'), findsNothing);
  });

  test('详情页状态行只映射运行态，装了没启动显示未启动', () {
    // 第三个详情页沿用已验收的文案，前两页的入口卡不走这个映射。
    expect(tvboxStatusLabel(const TvBoxStatus()), tvboxStatusIdle);
    expect(
      tvboxStatusLabel(const TvBoxStatus(phase: TvBoxPhase.notInstalled)),
      tvboxStatusIdle,
    );
    expect(
      tvboxStatusLabel(const TvBoxStatus(phase: TvBoxPhase.installed)),
      '未启动',
    );
    expect(
      tvboxStatusLabel(const TvBoxStatus(phase: TvBoxPhase.stopping)),
      '停止中',
    );
    expect(
      tvboxStatusLabel(const TvBoxStatus(phase: TvBoxPhase.running)),
      '运行中',
    );
    expect(
      tvboxStatusLabel(const TvBoxStatus(phase: TvBoxPhase.starting)),
      '启动中',
    );
    expect(
      tvboxStatusLabel(const TvBoxStatus(phase: TvBoxPhase.failed)),
      '失败中',
    );
  });

  test('未安装态判定：只有已装且非空态才显示操作行', () {
    expect(tvboxEnvHasPlugin(null), isFalse);
    expect(tvboxEnvHasPlugin(const TvBoxStatus()), isFalse);
    expect(
      tvboxEnvHasPlugin(
        const TvBoxStatus(phase: TvBoxPhase.notInstalled),
      ),
      isFalse,
    );
    for (final phase in [
      TvBoxPhase.installed,
      TvBoxPhase.starting,
      TvBoxPhase.running,
      TvBoxPhase.stopping,
      TvBoxPhase.failed,
    ]) {
      expect(
        tvboxEnvHasPlugin(TvBoxStatus(phase: phase)),
        isTrue,
        reason: 'phase=$phase',
      );
    }
  });

  test('停止行门控：仅运行中可停止', () {
    expect(tvboxEnvCanStop(null), isFalse);
    expect(tvboxEnvCanStop(const TvBoxStatus()), isFalse);
    for (final phase in [
      TvBoxPhase.notInstalled,
      TvBoxPhase.installed,
      TvBoxPhase.starting,
      TvBoxPhase.stopping,
      TvBoxPhase.failed,
    ]) {
      expect(
        tvboxEnvCanStop(TvBoxStatus(phase: phase)),
        isFalse,
        reason: 'phase=$phase 不该显示停止',
      );
    }
    expect(
      tvboxEnvCanStop(const TvBoxStatus(phase: TvBoxPhase.running)),
      isTrue,
    );
  });

  test('前两页的插件安装态显示已安装/未安装，不用运行态占位符', () {
    for (final phase in [
      TvBoxPhase.installed,
      TvBoxPhase.starting,
      TvBoxPhase.running,
      TvBoxPhase.stopping,
      TvBoxPhase.failed,
    ]) {
      expect(
        tvboxPluginStatusLabel(TvBoxStatus(phase: phase)),
        '已安装',
        reason: 'phase=$phase 应显示已安装',
      );
    }
    expect(
      tvboxPluginStatusLabel(const TvBoxStatus(phase: TvBoxPhase.notInstalled)),
      '未安装',
    );
    expect(tvboxPluginStatusLabel(null), '未安装');
  });

  test('插件行按原版显示版本与已安装状态', () {
    expect(tvboxPluginVersionSubtitle(null), tvboxPluginSubtitle);
    expect(
      tvboxPluginVersionSubtitle(const TvBoxStatus(version: '1.0.0')),
      '版本 1.0.0',
    );
    expect(tvboxPluginStatusLabel(null), '未安装');
    expect(
      tvboxPluginStatusLabel(const TvBoxStatus(phase: TvBoxPhase.notInstalled)),
      '未安装',
    );
    expect(
      tvboxPluginStatusLabel(const TvBoxStatus(phase: TvBoxPhase.installed)),
      '已安装',
    );
    expect(
      tvboxPluginStatusLabel(const TvBoxStatus(phase: TvBoxPhase.running)),
      '已安装',
    );
  });

  group('TvBoxController.install 进度透传', () {
    test('onProgress 被逐次转发给宿主，完成后返回结果', () async {
      final fake = _ProgressHost();
      final controller = TvBoxController(
        host: fake,
        zipOpener: () async => 'fake.zip',
      );
      final seen = <String>[];
      final msg = await controller.install(
        onProgress: (done, total) => seen.add('$done/$total'),
      );
      expect(msg, 'TVBox 环境插件已安装（版本 1.0.0）');
      expect(seen, ['1/3', '2/3', '3/3']);
      expect(fake.receivedPath, 'fake.zip');
    });

    test('文件选择取消时不触发安装、不回调进度', () async {
      final fake = _ProgressHost();
      final controller = TvBoxController(
        host: fake,
        zipOpener: () async => null,
      );
      var called = false;
      final msg = await controller.install(
        onProgress: (_, __) => called = true,
      );
      expect(msg, isNull);
      expect(called, isFalse);
      expect(fake.receivedPath, isNull);
    });
  });

  group('TvBoxController.openWindow 分流', () {
    test('运行中只重开窗口，不重走 start', () async {
      final fake = _WindowHost(phase: TvBoxPhase.running);
      final controller = TvBoxController(host: fake);
      await controller.openWindow();
      expect(fake.opened, 1);
      expect(fake.started, 0);
    });

    test('非运行中先后台 start 再开窗，手动点击必有窗口', () async {
      final fake = _WindowHost(phase: TvBoxPhase.installed);
      final controller = TvBoxController(host: fake);
      await controller.openWindow();
      expect(fake.started, 1);
      expect(fake.opened, 1);
    });

    test('启动中点击开窗：挂在 in-flight 启动上，就绪后才开窗', () async {
      final gate = Completer<void>();
      // 模拟自动启动正在进行：start 返回一个尚未完成的 future。
      final fake = _WindowHost(phase: TvBoxPhase.starting, startGate: gate.future);
      final controller = TvBoxController(host: fake);

      var finished = false;
      final opening = controller.openWindow().whenComplete(() => finished = true);
      await Future<void>.delayed(Duration.zero);
      // 启动还没就绪，不能提前开窗，也不能把这次点击丢掉。
      expect(fake.started, 1);
      expect(fake.opened, 0);
      expect(finished, isFalse);

      gate.complete();
      await opening;
      // 启动完成后紧接着开窗——一次点击完成复合入口的全部语义。
      expect(fake.opened, 1);
      expect(finished, isTrue);
    });
  });
}

/// 记录 openConfigWindow / start 调用次数与可控 phase 的宿主桩。
class _WindowHost extends TvBoxHost {
  _WindowHost({required this.phase, this.startGate});

  final TvBoxPhase phase;
  /// 非空时 start() 会挂在这里，用来模拟「已有启动正在进行中」。
  final Future<void>? startGate;
  int opened = 0;
  int started = 0;

  @override
  TvBoxStatus get status => TvBoxStatus(phase: phase);

  @override
  Future<void> openConfigWindow() async {
    opened++;
  }

  @override
  Future<void> start({
    void Function(String)? onStage,
    Duration bootTimeout = const Duration(seconds: 240),
    Duration portTimeout = const Duration(seconds: 30),
  }) async {
    started++;
    if (startGate != null) await startGate;
  }
}

/// 只记录 installFromZip 调用与进度回调的宿主桩，不碰真实 ZIP / 文件系统。
class _ProgressHost extends TvBoxHost {
  String? receivedPath;

  @override
  Future<TvBoxManifest> installFromZip(
    String zipPath, {
    void Function(int done, int total)? onProgress,
    void Function(String stage)? onStage,
    bool Function()? isCancelled,
  }) async {
    receivedPath = zipPath;
    onStage?.call('正在准备环境模板…');
    for (var i = 1; i <= 3; i++) {
      onProgress?.call(i, 3);
    }
    return const TvBoxManifest(version: '1.0.0', files: []);
  }
}

/// 安装会一直挂着、直到 cancelInstall() 被调用的宿主桩。
///
/// 真实链路是「置标志 → 后台 isolate 轮询发现 → 自己收尾」，桩里把它压缩成
/// 一个 Completer：UI 侧只需要验证取消入口存在、点了会发出唯一一条取消。
class _CancelHost extends TvBoxHost {
  final Completer<void> _cancelled = Completer<void>();
  int cancelRequests = 0;

  @override
  TvBoxStatus probeInstalled() =>
      const TvBoxStatus(phase: TvBoxPhase.notInstalled);

  @override
  void cancelInstall() {
    cancelRequests++;
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  @override
  Future<TvBoxManifest> installFromZip(
    String zipPath, {
    void Function(int done, int total)? onProgress,
    void Function(String stage)? onStage,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(1, 100);
    await _cancelled.future;
    // 给「正在取消安装…」一个可观察的窗口，也模拟 worker 收尾要花的时间。
    await Future<void>.delayed(const Duration(milliseconds: 20));
    onProgress?.call(2, 100);
    throw const TvBoxInstallCancelled();
  }
}
