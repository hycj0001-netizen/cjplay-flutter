/// LaiCuiBa 侧自建的「TVBox 兼容环境」宿主。
///
/// 原版 BieCuiLe 靠一个闭源的 `tvbox_process.exe` 编排整套环境，且写死
/// `-gpu host` + 自带 android-30 镜像，在本机 boot 不起来（见项目记忆
/// 2026-12-12）。本服务用 Dart 直接编排已 100% 验证可行的链路：
///
///   emulator(-no-window, swiftshader) → 等 boot_completed
///     → adb install tvbox-host.apk
///     → am start DesktopHostActivity --es desktop_host_token <64 hex>
///     → adb forward tcp:9978 tcp:9978、tcp:10079 tcp:10079
///     → 等 9978（播放代理）与 10079（jar 中转）都可达
///     → scrcpy 把宿主画面投到 Windows 窗口
///
/// 运行环境不随主程序分发，而是像原版一样从「TVBox 环境插件 ZIP」导入。
/// ZIP 结构对齐原版：tvbox-runtime.json（version + bytes/sha256）、
/// sdk/（emulator + android-34 镜像 + adb）、mirror/（scrcpy），
/// 外加 avd-template/（已验证可 boot 的 AVD 模板 —— 用来替代原版那段闭源的
/// 「现场生成 AVD」逻辑，是唯一必要的结构差异）。
///
/// **宿主 apk 例外，不归插件管**：原版把它放在 Windows 安装包自己的
/// `data/tvbox-host.apk`，随每次发版更新。这样合理——宿主 apk 与客户端协议
/// 是绑在一起的（包名、`desktop_host_token`、RPC 口），必须跟客户端同版本；
/// 而 emulator + 系统镜像是另一套重量级东西，几年才换一次。两者混在一个
/// 插件里，就会出现「为了换 17MB 的 apk 重新下 1.6GB 环境」的蠢事。
/// 插件本身是「配一次就不动」的养老包，因此**一个 apk 也不带**；
/// [TvBoxPaths.apkPath] 只认应用包内的那一个副本。
///
/// 磁盘上「引擎」与「用户数据」严格分离，对应原版文案「更新软件无需重新
/// 下载环境，源配置登录信息会保留」：插件升级只替换引擎目录；真正的 AVD
/// （userdata qcow2 里存着源配置和登录态）在独立数据目录，升级时原地保留。
///
/// 设计约束（与项目风格一致）：
/// - 一切外部副作用（进程启动、文件读写、端口探测、计时）都可注入，
///   因此可在桌面测试里用假实现覆盖状态机全路径，无需真的起 emulator。
/// - 不枚举/解释任何源 action；本文件只管环境生命周期。
/// - token 规则来自逆向：必须匹配 `[a-f0-9]{64}`，同时是宿主 NanoHTTPD
///   的 `x-host-token`；由我们自己生成、**只在内存里**，与原版一致不落盘。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'port_probe.dart';
import 'source_host.dart';
import 'remote_jar_host.dart';
import 'jar_stager.dart';

// ---------------------------------------------------------------------------
// 公开状态模型
// ---------------------------------------------------------------------------

/// 兼容环境的生命周期状态。UI 直接据此渲染状态行与按钮可用性。
enum TvBoxPhase {
  /// 未导入插件（默认态）。
  notInstalled,

  /// 插件已导入但未启动。
  installed,

  /// 正在启动（emulator boot / 装 apk / forward 中），按钮应禁用。
  starting,

  /// 环境就绪：emulator boot 完成、宿主前台、播放代理 9978 与 jar 中转
  /// 10079 都可达。两个端口缺一不可——只保证 9978 时，jar 源（`csp_*`）
  /// 会在冷启动窗口里撞上「连不上兼容宿主」。
  running,

  /// 正在停止。
  stopping,

  /// 启动或安装失败，[TvBoxStatus.message] 给出原因。
  failed,
}

/// 某一时刻的环境状态快照。
@immutable
class TvBoxStatus {
  const TvBoxStatus({
    this.phase = TvBoxPhase.notInstalled,
    this.version,
    this.message,
  });

  final TvBoxPhase phase;
  final String? version;
  final String? message;

  bool get isReady => phase == TvBoxPhase.running;
  bool get isBusy =>
      phase == TvBoxPhase.starting || phase == TvBoxPhase.stopping;

  TvBoxStatus copyWith({
    TvBoxPhase? phase,
    String? version,
    String? message,
    bool clearMessage = false,
  }) {
    return TvBoxStatus(
      phase: phase ?? this.phase,
      version: version ?? this.version,
      message: clearMessage ? null : (message ?? this.message),
    );
  }
}

/// 全局状态源：设置页父行（显示 未安装/已安装/运行中）与子页共用，
/// 安装或启动成功后一处更新，两处同时刷新。初始 null 表示尚未探测。
final ValueNotifier<TvBoxStatus?> tvboxStatus = ValueNotifier<TvBoxStatus?>(null);

// ---------------------------------------------------------------------------
// 插件清单
// ---------------------------------------------------------------------------

/// manifest.json 里一条受校验的文件记录。
@immutable
class TvBoxManifestFile {
  const TvBoxManifestFile({
    required this.path,
    required this.bytes,
    required this.sha256,
  });

  final String path;
  final int bytes;
  final String sha256;

  factory TvBoxManifestFile.fromJson(Map<String, dynamic> j) {
    return TvBoxManifestFile(
      path: '${j['path'] ?? ''}',
      bytes: (j['bytes'] as num?)?.toInt() ?? 0,
      sha256: '${j['sha256'] ?? ''}'.toLowerCase(),
    );
  }
}

/// 插件清单，与原版 `tvbox-runtime.json` 同构：`{version, files:[...]}`。
@immutable
class TvBoxManifest {
  const TvBoxManifest({
    required this.version,
    required this.files,
  });

  final String version;
  final List<TvBoxManifestFile> files;

  factory TvBoxManifest.fromJson(Map<String, dynamic> j) {
    final rawFiles = j['files'];
    final files = <TvBoxManifestFile>[];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        if (item is Map<String, dynamic>) files.add(TvBoxManifestFile.fromJson(item));
      }
    } else if (rawFiles is Map) {
      // 兼容原版按路径索引的 map 形态：{path: {bytes, sha256}}。
      rawFiles.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          files.add(TvBoxManifestFile(
            path: '$key',
            bytes: (value['bytes'] as num?)?.toInt() ?? 0,
            sha256: '${value['sha256'] ?? ''}'.toLowerCase(),
          ));
        }
      });
    }
    return TvBoxManifest(
      version: '${j['version'] ?? '0'}',
      files: files,
    );
  }
}

// ---------------------------------------------------------------------------
// 路径约定
// ---------------------------------------------------------------------------

/// 路径解析。[engineRoot] 是可随插件升级替换的引擎目录，[dataRoot] 是
/// 独立持久的用户数据目录（AVD），两者绝不混在一起。
/// 可注入 [rootOverride] / [dataRootOverride] 以便测试。
class TvBoxPaths {
  TvBoxPaths({
    Directory? rootOverride,
    Directory? dataRootOverride,
    Directory? bundleRootOverride,
  })  : engineRoot = rootOverride ?? Directory(_defaultEngineRoot()),
        dataRoot = dataRootOverride ?? Directory(_defaultDataRoot()),
        bundleRoot = bundleRootOverride ?? Directory(_defaultBundleRoot());

  /// 引擎目录：插件 ZIP 解压所得，升级时整体替换。
  /// 对齐原版 environment_plugins/tvbox-android/engine 的语义。
  final Directory engineRoot;

  /// 用户数据目录：AVD 所在，插件升级时绝不触碰。
  /// 对齐原版 tvbox-runtime/avd 的语义。
  final Directory dataRoot;

  /// Windows 应用包根（exe 所在目录）。宿主 apk 跟着它走，见 [apkPath]。
  final Directory bundleRoot;

  /// 兼容旧调用方：root 仍指向引擎目录。
  Directory get root => engineRoot;

  static String _appDataRoot() {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return p.join(appData, 'LaiCuiBa', 'LaiCuiBa');
      }
    }
    return Directory.current.path;
  }

  /// Windows 应用包根：安装目录（exe 所在）。原版把宿主 apk 放在其 data/ 下，
  /// 我们照此解析，见 [TvBoxPaths.apkPath]。
  static String _defaultBundleRoot() => p.dirname(Platform.resolvedExecutable);

  static String _defaultEngineRoot() {
    final base = _appDataRoot();
    if (base == Directory.current.path) return p.join(base, '.tvbox-engine');
    return p.join(base, 'environment_plugins', 'tvbox-android', 'engine');
  }

  static String _defaultDataRoot() {
    final base = _appDataRoot();
    if (base == Directory.current.path) return p.join(base, '.tvbox-runtime');
    return p.join(base, 'tvbox-runtime');
  }

  String get versionFile => p.join(engineRoot.path, 'version.json');

  /// SDK root 就是 ZIP 里的 sdk/，emulator 与 system-images 都在其下。
  String get sdkDir => p.join(engineRoot.path, 'sdk');
  String get emulatorDir => p.join(sdkDir, 'emulator');
  String get emulatorExe => p.join(emulatorDir, 'emulator.exe');
  String get adbExe => p.join(sdkDir, 'platform-tools', 'adb.exe');

  /// 宿主 apk 只随客户端安装包分发：`<应用包>/data/tvbox-host.apk`。
  ///
  /// 原版就放在这里，由 `windows/CMakeLists.txt` 的 install 规则随构建复制
  /// 进来（不进 Flutter assets，免得 17MB 也塞进 Android 包）。插件不参与：
  /// 它是「配一次就不动」的养老包，而 apk 与客户端协议绑定、要跟客户端同版本。
  ///
  /// 曾经在这里给老插件留过 `<引擎>/sdk/tvbox-host.apk` 的回退，已删除：
  /// 早期插件里那份是原版 `com.langhuan.tv`，回退过去只会装上一个包名对不上、
  /// `am start` 永远起不来的宿主，且报错指向不了根因。
  String get apkPath => p.join(bundleRoot.path, 'data', 'tvbox-host.apk');

  /// 插件内的 AVD 模板（只读种子）：首次安装时复制到 dataRoot。
  String get avdTemplateDir => p.join(engineRoot.path, 'avd-template');

  /// 真正运行的 AVD 在用户数据目录，升级插件不会覆盖。
  String get avdDir => p.join(dataRoot.path, 'avd');

  /// 插件 ZIP 里 AVD 模板的名字，只用于打包与首次复制的源。
  String get avdTemplateName => 'TVBox_Host';

  /// 用户数据里真正创建并启动的 AVD 名字。emulator -avd、.ini、安装判定
  /// 都跟随这里；与模板名刻意分开，两者可以独立命名。
  String get avdName => 'LaiCuiBa_TVBox';

  String get scrcpyDir => p.join(engineRoot.path, 'mirror');
  String get scrcpyExe => p.join(scrcpyDir, 'scrcpy.exe');

  /// **旧**版本把宿主 token 明文存在这里。现在 token 不落盘（见
  /// [TvBoxHost.token]），该路径只用于启动时清掉残留文件——存过就说明
  /// 这份凭证曾在磁盘上待过，必须擦掉。
  String get legacyTokenFile => p.join(dataRoot.path, 'host-token.txt');

  /// emulator 的 stdout/stderr 日志。放在用户数据目录，升级插件不会被删；
  /// 每次启动截断重写（只保留本次），便于直接看当前这次卡在哪。
  String get emulatorLogFile => p.join(dataRoot.path, 'emulator.log');

  /// 上次成功安装的宿主 apk 指纹（bytes:mtime）。放用户数据目录，插件
  /// 升级不删——升级后新 apk 指纹会变，从而触发重装宿主；否则可跳过。
  String get hostStampFile => p.join(dataRoot.path, 'host-apk-stamp.txt');

  /// 安装暂存目录：必须在 engineRoot 之外，否则落成时删 root 会连 staging 一起删。
  String get stagingDir => '${engineRoot.path}__staging';

  /// 所有关键部件是否齐全（判定「已安装」）。
  /// AVD 必须在 dataRoot 下就位；只装了引擎不算可用。
  ///
  /// 宿主 apk 不在此判定内：它属于客户端安装包、不属于插件安装态。把它算进
  /// 来会让「插件装好了但客户端 data/ 里缺 apk」显示成「环境未安装」，把人
  /// 引去重下 1.6GB 插件（真正该做的是重装客户端）。apk 缺失在 [start] 里
  /// 直接报出它该在哪。
  bool get isInstalled =>
      File(emulatorExe).existsSync() &&
      File(adbExe).existsSync() &&
      Directory(p.join(avdDir, '$avdName.avd')).existsSync();
}

// ---------------------------------------------------------------------------
// 异常
// ---------------------------------------------------------------------------

class TvBoxHostException implements Exception {
  const TvBoxHostException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TvBoxInstallCancelled implements Exception {
  const TvBoxInstallCancelled();
}

// ---------------------------------------------------------------------------
// 可注入的外部副作用
// ---------------------------------------------------------------------------

/// 启动一个子进程。生产用 [Process.start]；测试注入假进程。
typedef TvBoxProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
});

/// 按 pid 终止整个进程树。emulator.exe 会 spawn qemu-system-x86_64-headless.exe，
/// 单 kill 父进程会把 qemu 变成孤儿、继续占着 5568（见项目记忆 2026-12-13）。
/// 生产用 taskkill /T /F；测试注入假实现记录调用。
typedef TvBoxProcessTreeKiller = Future<void> Function(int pid);

/// Windows 上杀进程树：/T 连同所有子进程，/F 强制。这样 emulator.exe 拉起的
/// qemu 子进程会一起退出，不会残留占用 5568。其他平台退回 kill 单进程
/// （Unix 上 Process.kill 语义与进程组相关，且本项目只在 Windows 分发）。
Future<void> _defaultProcessTreeKiller(int pid) async {
  if (Platform.isWindows) {
    try {
      // taskkill 找不到时可执行文件会抛，而它找到但失败（进程已退出、拒绝
      // 访问）时只返回非零退出码。两种情况都必须继续往下走：这里直接
      // return 会让调用方的 catch 兜底永远不触发，面板显示「停止中」而
      // emulator/qemu 还在跑、5568 仍被占着。
      final result =
          await Process.run('taskkill', <String>['/PID', '$pid', '/T', '/F']);
      if (result.exitCode == 0) return;
    } on Object {
      // taskkill 不在 PATH 或调用失败时回退到直接 kill。
    }
  }
  Process.killPid(pid, ProcessSignal.sigterm);
}

/// 持续把一个子进程的输出流写入日志文件。
///
/// 必须在 [Process.start] 返回后立即调用并持续 [listen]：Windows 上没人读的
/// stdout/stderr 管道缓冲区写满后，emulator 会阻塞在写日志上——表现为 CPU 不
/// 推进、5568 端口不监听、"启动卡死"（见项目记忆 2026-12-13 实测）。
/// 因此这既是诊断手段（拿到卡死前的报错原文），也可能本身就是修复。
/// 测试注入空实现，避免真读写文件。
typedef TvBoxOutputCapture = Future<void> Function(
  Process process,
  String logPath,
  String label,
);

/// 探测 9978 是否可用（HTTP 根路径返回即算可达，404 属正常）。
typedef TvBoxPortProbe = Future<bool> Function(int port);

/// 计时等待（测试里可跳过真实 sleep）。
typedef TvBoxSleeper = Future<void> Function(Duration duration);

/// 执行一次 adb 命令并返回 stdout。args 不含 `-s <serial>`，由实现补全。
/// 生产用真实 Process.run；测试注入假实现，避免真的依赖 adb。
typedef TvBoxAdbRunner = Future<String> Function(
  List<String> args, {
  Map<String, String>? environment,
});

Future<Process> _defaultProcessStarter(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) {
  return Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
  );
}

/// 默认输出捕获：把进程的 stdout/stderr 逐行带时间戳追加到 [logPath]。
///
/// 流会被完整 drain（listen 到 done），这本身就避免管道写满导致的子进程阻塞。
/// 写文件失败一律吞掉——日志是诊断辅助，绝不能因它让启动链路失败。
Future<void> _defaultOutputCapture(
  Process process,
  String logPath,
  String label,
) async {
  late final IOSink sink;
  try {
    final file = File(logPath);
    if (file.parent.existsSync() == false) {
      file.parent.createSync(recursive: true);
    }
    sink = file.openWrite(mode: FileMode.append, encoding: utf8);
  } on Object {
    return;
  }

  // 所有写入都走这里并吞掉异常。日志纯粹是诊断辅助，绝不能让它抛未捕获异常
  // 打断主流程（曾经因流 done 后 close 了 sink、exitCode/残留数据再写而崩溃：
  // "Bad state: StreamSink is bound to a stream"）。
  void append(String line) {
    try {
      sink.writeln(line);
      // 边写边落盘：卡死时进程不会退出，等 close 才 flush 就看不到现场了。
      sink.flush().catchError((Object _) {});
    } on Object {
      // ignore
    }
  }

  void write(String stream, List<int> bytes) {
    final stamp = DateTime.now().toIso8601String();
    final text = utf8.decode(bytes, allowMalformed: true).trimRight();
    if (text.isEmpty) return;
    for (final line in text.split('\n')) {
      append('[$stamp] [$label/$stream] $line');
    }
  }

  // 持续 listen 把管道读干，这本身就避免缓冲区写满导致 emulator 卡死。
  // 不主动 close sink：每次启动前会截断日志，且 close 后仍有数据到达会崩。
  process.stdout.listen(
    (bytes) => write('out', bytes),
    onError: (Object _) {},
    cancelOnError: true,
  );
  process.stderr.listen(
    (bytes) => write('err', bytes),
    onError: (Object _) {},
    cancelOnError: true,
  );
  // 记录退出码：非阻塞。emulator 正常运行数小时，绝不能 await 它退出。
  process.exitCode.then((code) {
    append('[${DateTime.now().toIso8601String()}] [$label/exit] code=$code');
  }).catchError((Object _) {});
}

const String _adbSerial = 'emulator-5568';

/// 插件清单文件名，与原版 BieCuiLe 一致。
const String _manifestName = 'tvbox-runtime.json';

/// 递归复制目录（用于把 ZIP 里的 AVD 模板首次落到用户数据目录）。
/// 只做文件复制，不删除目标里已存在的东西——用户数据绝不能被覆盖。
void _copyTreeIfMissing(Directory src, Directory dst) {
  if (!src.existsSync()) return;
  dst.createSync(recursive: true);
  for (final entity in src.listSync(recursive: true, followLinks: false)) {
    final rel = p.relative(entity.path, from: src.path);
    final target = p.join(dst.path, rel);
    if (entity is Directory) {
      Directory(target).createSync(recursive: true);
    } else if (entity is File && !File(target).existsSync()) {
      File(target).parent.createSync(recursive: true);
      entity.copySync(target);
    }
  }
}

/// 后台安装 isolate 的入口：解压 + 逐文件 SHA256 校验 + 替换引擎 + 复制
/// AVD 模板，全部在独立 isolate 里执行，UI isolate 只负责收消息。
///
/// 消息协议（全部为可跨 isolate 传递的基础类型）：
/// - `{'control': <port>}`：worker 的控制口，主 isolate 用它发 `'cancel'`；
/// - `<int>[done, total]`：解压进度；
/// - `{'stage': 'template'}`：进入 AVD 模板复制阶段（无百分比）；
/// - `{'ok': true, 'manifest': <清单原文>}`：成功，带回清单 JSON 供主端解析；
/// - `{'ok': false, 'error': <中文原因>}`：失败，暂存目录已被清理；
/// - `{'ok': false, 'cancelled': true}`：取消，句柄与暂存同样已清理。
///
/// 为什么是 `async` 并在每个文件后 `await`：取消只能协作完成。端口消息只有
/// isolate 回到事件循环时才投递，纯同步的解压循环永远收不到取消信号；同理，
/// 用 `Isolate.kill` 强行结束会连 ZIP 与输出句柄一起丢掉，Windows 上那些文件
/// 锁死到进程退出，暂存目录也删不掉。
Future<void> _tvboxInstallWorker(Map<String, Object?> job) async {
  final send = job['send'] as SendPort;
  final zipPath = job['zipPath'] as String;
  final stagingDir = job['stagingDir'] as String;
  final engineRoot = job['engineRoot'] as String;
  final versionFile = job['versionFile'] as String;
  final manifestName = job['manifestName'] as String;
  final avdTarget = job['avdTarget'] as String?;
  final avdTemplate = job['avdTemplate'] as String?;

  final staging = Directory(stagingDir);
  InputFileStream? input;
  // 先把自己的控制口交给主 isolate，再开始干活：越早建立，取消越早生效。
  final control = ReceivePort();
  send.send(<String, Object?>{'control': control.sendPort});
  var cancelled = false;
  control.listen((message) {
    if (message == 'cancel') cancelled = true;
  });
  try {
    final stream = InputFileStream(zipPath);
    input = stream;
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(stream);
    } on Object {
      send.send(<String, Object?>{
        'ok': false,
        'error': '不是有效的插件 ZIP：${p.basename(zipPath)}',
      });
      return;
    }

    final manifestEntry =
        archive.findFile(manifestName) ?? archive.findFile('manifest.json');
    if (manifestEntry == null) {
      send.send(<String, Object?>{
        'ok': false,
        'error': '缺少 TVBox 环境插件清单（$manifestName）',
      });
      return;
    }

    final String manifestJson;
    final Map<String, String> expected;
    final String version;
    try {
      manifestJson = utf8.decode(manifestEntry.content);
      final manifest = TvBoxManifest.fromJson(
        jsonDecode(manifestJson) as Map<String, dynamic>,
      );
      version = manifest.version;
      expected = <String, String>{
        for (final f in manifest.files) f.path.replaceAll('\\', '/'): f.sha256,
      };
    } on Object {
      send.send(<String, Object?>{'ok': false, 'error': '插件清单格式不正确'});
      return;
    }

    // 解压到暂存目录，成功后再替换正式引擎目录，避免半安装态。
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);

    final entries = archive.files.where((e) => e.isFile).toList();
    final total = entries.length;
    final bad = <String>[];
    var done = 0;
    for (final entry in entries) {
      if (cancelled) throw const TvBoxInstallCancelled();
      final safe = entry.name.replaceAll('\\', '/');
      if (safe.startsWith('/') || safe.contains('..')) continue; // 防目录穿越。
      final outPath = p.join(staging.path, safe);
      File(outPath).parent.createSync(recursive: true);

      // 边写边算 hash：4GB 的 system.img 不会整块进内存。
      final hasher = _HashingOutput(OutputFileStream(outPath));
      try {
        entry.writeContent(hasher);
        hasher.flush();
      } finally {
        // 写失败（CRC 错、磁盘满）也必须关掉输出流：拖着一个打开的句柄，
        // 暂存目录在 Windows 上删不掉，半安装态会一直占着几十 GB。
        try {
          hasher.closeSync();
        } on Object {
          // 已关闭或底层已失效，交给上层清理。
        }
      }

      final want = expected[safe];
      if (want != null && hasher.digestHex() != want) bad.add(safe);
      done++;
      // 节流：每 4 个文件或最后一个才发消息，避免万级消息淹没主 isolate。
      if (done % 4 == 0 || done == total) send.send(<int>[done, total]);
      // 让出一轮事件循环：控制口的取消消息只有 isolate 回到事件循环才投递，
      // 否则这个同步循环会一路跑到结束，取消永远排不上队。
      await Future<void>.delayed(Duration.zero);
    }
    input.close();
    input = null; // 释放 ZIP 句柄：Windows 上未关闭会锁文件，覆盖升级失败。

    if (cancelled) throw const TvBoxInstallCancelled();

    if (bad.isNotEmpty) {
      staging.deleteSync(recursive: true);
      send.send(<String, Object?>{
        'ok': false,
        'error': '插件文件校验失败（${bad.length} 个）：${bad.take(3).join('、')}',
      });
      return;
    }

    // 落成：只删「引擎」目录并替换。用户数据目录绝不参与删除。
    final engine = Directory(engineRoot);
    if (engine.existsSync()) engine.deleteSync(recursive: true);
    engine.createSync(recursive: true);
    for (final entity in staging.listSync(recursive: false)) {
      entity.renameSync(p.join(engineRoot, p.basename(entity.path)));
    }
    staging.deleteSync(recursive: true);
    File(versionFile).writeAsStringSync(jsonEncode({'version': version}));

    // 首次安装才复制 AVD 模板：已存在就是用户数据（源配置/登录态），不动。
    if (avdTarget != null &&
        avdTemplate != null &&
        !Directory(avdTarget).existsSync()) {
      send.send(<String, Object?>{'stage': 'template'});
      _copyTreeIfMissing(Directory(avdTemplate), Directory(avdTarget));
    }

    send.send(<String, Object?>{
      'ok': true,
      'manifest': manifestJson,
      'version': version,
      'files': total,
    });
  } on TvBoxInstallCancelled {
    // 取消是自己退出的：句柄与暂存都在这里收干净，再告诉主端「是取消」，
    // 免得页面把它当成一次失败。
    _closeQuietly(input);
    _deleteTreeQuietly(staging);
    send.send(<String, Object?>{'ok': false, 'cancelled': true});
  } on Object catch (e) {
    _deleteTreeQuietly(staging);
    _closeQuietly(input);
    send.send(<String, Object?>{'ok': false, 'error': '解压插件失败：$e'});
  } finally {
    // 控制口不关，这个 isolate 就永远不退出。
    control.close();
    // 兜底：任何路径漏掉的 ZIP 句柄都在这里收掉（成功路径已置 null）。
    _closeQuietly(input);
  }
}

void _closeQuietly(InputFileStream? input) {
  try {
    input?.close();
  } on Object {
    // 已关闭或句柄已失效。
  }
}

void _deleteTreeQuietly(Directory dir) {
  try {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  } on Object {
    // 删不掉只影响磁盘占用，不影响状态正确性。
  }
}

Future<String> _defaultAdbRunner(
  String adbExe,
  List<String> args, {
  Map<String, String>? environment,
}) async {
  final proc = await Process.run(
    adbExe,
    <String>['-s', _adbSerial, ...args],
    environment: environment,
  );
  if (proc.exitCode != 0) {
    final err = '${proc.stderr}'.trim();
    throw TvBoxHostException(
      'adb ${args.first} 失败：${err.isEmpty ? '${proc.exitCode}' : err}',
    );
  }
  return '${proc.stdout}';
}

/// 包装一个 OutputStream，边写盘边算 SHA256。
///
/// archive 的解压走 `entry.writeContent(output)` 会分块写 [OutputFileStream]，
/// 这里在每次 write 时把字节喂给 [Hash]，从而"边解压边校验"，全程流式：
/// 4GB 的 system.img 不会整块进内存（否则必 OOM）。
class _HashingOutput extends OutputStream {
  _HashingOutput(this._inner) : super(byteOrder: ByteOrder.littleEndian);

  final OutputStream _inner;
  late final _DigestSink _digestSink = _DigestSink();
  late final ByteConversionSink _sink =
      sha256.startChunkedConversion(_digestSink);

  String digestHex() {
    _sink.close();
    return _digestSink.value ?? '';
  }

  @override
  int get length => _inner.length;

  @override
  void open() => _inner.open();

  @override
  Future<void> close() => _inner.close();

  @override
  void closeSync() => _inner.closeSync();

  @override
  bool get isOpen => _inner.isOpen;

  @override
  void clear() => _inner.clear();

  @override
  void flush() => _inner.flush();

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);

  @override
  void writeByte(int value) {
    _inner.writeByte(value);
    _sink.add(<int>[value]);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _inner.writeBytes(bytes, length: length);
    final end = length ?? bytes.length;
    _sink.add(bytes is Uint8List
        ? Uint8List.sublistView(bytes, 0, end)
        : bytes.sublist(0, end));
  }

  @override
  void writeRange(Uint8List bytes, int start, int end) {
    _inner.writeRange(bytes, start, end);
    _sink.add(Uint8List.sublistView(bytes, start, end));
  }

  @override
  void reserve(int total) => _inner.reserve(total);

  @override
  void writeStream(InputStream stream) {
    // 分块读，避免整块 toUint8List。
    while (!stream.isEOS) {
      final chunk = stream.readBytes(1024 * 1024).toUint8List();
      if (chunk.isEmpty) break;
      writeBytes(chunk);
    }
  }
}

class _DigestSink implements Sink<Digest> {
  String? value;
  @override
  void add(Digest digest) => value = digest.toString();
  @override
  void close() {}
}

// ---------------------------------------------------------------------------
// 主服务
// ---------------------------------------------------------------------------

/// TVBox 兼容环境的安装与生命周期编排。
class TvBoxHost {
  TvBoxHost({
    TvBoxPaths? paths,
    TvBoxProcessStarter? processStarter,
    TvBoxOutputCapture? outputCapture,
    TvBoxPortProbe? portProbe,
    TvBoxSleeper? sleeper,
    RandomSource? randomSource,
    TvBoxProcessTreeKiller? processTreeKiller,
    Future<String> Function(
      List<String> args, {
      Map<String, String>? environment,
    })?
        adbRunner,
    void Function(TvBoxStatus)? onStatus,
  })  : paths = paths ?? TvBoxPaths(),
        // ignore: prefer_initializing_formals  // param 名与私有字段名不同，无法用初始化形参
        _onStatus = onStatus,
        _startProcess = processStarter ?? _defaultProcessStarter,
        _captureOutput = outputCapture ?? _defaultOutputCapture,
        _probePort = portProbe ?? probeLocalPort,
        _sleep = sleeper ?? ((d) => Future<void>.delayed(d)),
        _random = randomSource ?? defaultRandomSource,
        _killTree = processTreeKiller ?? _defaultProcessTreeKiller {
    _adbRunner = adbRunner ??
        ((args, {environment}) =>
            _defaultAdbRunner(this.paths.adbExe, args, environment: environment));
  }

  /// guest 里宿主 apk 的包名。改这里就必须同步换插件 ZIP 里的 apk，
  /// 否则 pm path 查不到包、am start 也找不到组件。
  static const String hostPackageName = 'app.laicuiba.tv';

  final TvBoxPaths paths;
  final TvBoxProcessStarter _startProcess;
  final TvBoxOutputCapture _captureOutput;
  final TvBoxProcessTreeKiller _killTree;
  final TvBoxPortProbe _probePort;
  final TvBoxSleeper _sleep;
  final RandomSource _random;
  late final Future<String> Function(
    List<String> args, {
    Map<String, String>? environment,
  }) _adbRunner;
  final void Function(TvBoxStatus)? _onStatus;

  Process? _emulator;
  Process? _scrcpy;
  TvBoxStatus _status = const TvBoxStatus();
  TvBoxStatus get status => _status;

  /// Test-only fixed answer for [probeInstalled].
  ///
  /// A developer's own machine usually has the plugin installed, so an honest
  /// disk probe makes the settings copy non-deterministic. Tests that assert
  /// that copy pin the state here instead of touching the real directory.
  @visibleForTesting
  static TvBoxStatus? debugProbedStatus;

  bool _cancelled = false;
  void cancelInstall() => _cancelled = true;

  void _emit(TvBoxStatus next) {
    _status = next;
    _onStatus?.call(next);
    tvboxStatus.value = next;
  }

  /// 读取插件状态（不启动任何进程）。供设置页进入时刷新状态行。
  ///
  /// 启动态（启动中/运行中/停止中/失败）优先于静态的「已安装」：进入设置页
  /// 刷新时不能把正在运行的环境冲回「已安装」。只有当前没有任何启动态时，
  /// 探测到插件存在才落到「已安装」；插件被卸载则一律回到「未安装」。
  TvBoxStatus probeInstalled() {
    final forced = debugProbedStatus;
    if (forced != null) {
      _emit(forced);
      return _status;
    }
    if (!paths.isInstalled) {
      _emit(const TvBoxStatus(phase: TvBoxPhase.notInstalled));
      return _status;
    }
    final version = _readVersion();
    final phase = _status.phase;
    final hasLiveState = phase == TvBoxPhase.starting ||
        phase == TvBoxPhase.running ||
        phase == TvBoxPhase.stopping ||
        phase == TvBoxPhase.failed;
    if (hasLiveState) {
      // 保留启动态与阶段文案，只把版本刷新成磁盘上的真实值。
      _emit(_status.copyWith(version: version));
    } else {
      _emit(TvBoxStatus(phase: TvBoxPhase.installed, version: version));
    }
    return _status;
  }

  String? _readVersion() {
    try {
      final file = File(paths.versionFile);
      if (!file.existsSync()) return null;
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      return '${j['version'] ?? ''}';
    } on Object {
      return null;
    }
  }

  // -------------------------------------------------------------------------
  // 安装
  // -------------------------------------------------------------------------

  /// 只读扫描插件 ZIP 的清单：不解压、不写磁盘、不把大文件读进内存。
  /// archive 的 decodeStream 只建索引；清单是小文件，读 content 安全。
  /// 清单名对齐原版 tvbox-runtime.json，同时兼容早期自制包的 manifest.json。
  Future<TvBoxManifest> scanZip(String zipPath) async {
    final file = File(zipPath);
    if (!file.existsSync()) {
      throw TvBoxHostException('插件文件不存在：$zipPath');
    }
    // 必须持有流引用并 close：Windows 上未关闭的 InputFileStream 会锁住
    // ZIP 文件，导致用户「用同一 ZIP 路径覆盖升级」时失败。
    final input = InputFileStream(zipPath);
    Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } on Object {
      input.close();
      throw TvBoxHostException('不是有效的插件 ZIP：${p.basename(zipPath)}');
    }
    try {
      final manifestEntry = archive.findFile(_manifestName) ??
          archive.findFile('manifest.json');
      if (manifestEntry == null) {
        throw const TvBoxHostException(
          '缺少 TVBox 环境插件清单（tvbox-runtime.json）',
        );
      }
      final text = utf8.decode(manifestEntry.content);
      return TvBoxManifest.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } on TvBoxHostException {
      rethrow;
    } on Object {
      throw const TvBoxHostException('插件清单格式不正确');
    } finally {
      input.close();
    }
  }

  /// 安装插件：后台 isolate 内流式解压 + 边写边校验 SHA256 → 替换引擎目录
  /// → 首次安装复制 AVD 模板。
  ///
  /// 为什么整段搬进 isolate：插件包 800 MB～1.6 GB，解压、逐文件 SHA256、
  /// 复制 AVD 模板全是阻塞 I/O。此前这些同步 I/O 直接跑在 Dart UI isolate
  /// 里，Windows 上表现为窗口假死（raster 拿不到新帧、进度停在「正在选择
  /// 文件…」）；恢复后排队累积的手势还会二次触发文件选择器，凭空多弹一个
  /// 文件框。现在 UI isolate 只剩消息收发，全程可响应。
  ///
  /// 关键：只替换 [TvBoxPaths.engineRoot]（引擎），绝不碰 [TvBoxPaths.dataRoot]。
  /// AVD 模板仅在用户数据目录还没有 AVD 时复制过去；已存在的 AVD（含源配置/
  /// 登录态的 qcow2）原样保留，实现「升级插件不丢用户数据」。
  /// [onProgress] 回调 (已完成文件数, 总数)；[onStage] 非解压阶段的文案；
  /// [isCancelled] 每 200ms 轮询一次（也随每条进度再问一次），命中即让后台
  /// isolate 自己收尾退出——不从外面 kill。
  Future<TvBoxManifest> installFromZip(
    String zipPath, {
    void Function(int done, int total)? onProgress,
    void Function(String stage)? onStage,
    bool Function()? isCancelled,
  }) async {
    _cancelled = false;
    if (!File(zipPath).existsSync()) {
      throw TvBoxHostException('插件文件不存在：$zipPath');
    }
    if (isCancelled?.call() == true) throw const TvBoxInstallCancelled();
    final avd = Directory(p.join(paths.avdDir, '${paths.avdName}.avd'));
    final job = <String, Object?>{
      'zipPath': zipPath,
      'stagingDir': paths.stagingDir,
      'engineRoot': paths.engineRoot.path,
      'versionFile': paths.versionFile,
      'manifestName': _manifestName,
      'avdTemplate': p.join(
        paths.avdTemplateDir,
        '${paths.avdTemplateName}.avd',
      ),
      // 已经存在就不复制：那是用户数据（源配置/登录态），一个字节都不能动。
      'avdTarget': avd.existsSync() ? null : avd.path,
    };

    final receive = ReceivePort();
    job['send'] = receive.sendPort;
    final done = Completer<Map<String, Object?>>();
    var killed = false;
    late final Isolate isolate;
    try {
      isolate = await Isolate.spawn(_tvboxInstallWorker, job);
    } on Object catch (e) {
      receive.close();
      throw TvBoxHostException('安装进程启动失败：$e');
    }

    SendPort? workerControl;
    var cancelSent = false;
    Timer? watchdog;

    // 取消只发信号，不 kill：kill 会把 ZIP 与输出句柄一起丢掉，Windows 上
    // 那些文件锁死到进程退出，暂存目录也就删不掉了。worker 收到信号后自己
    // 关句柄、删暂存，再回一条 `cancelled`。
    void requestCancel() {
      if (cancelSent || done.isCompleted) return;
      cancelSent = true;
      workerControl?.send('cancel');
      // 兜底：worker 正卡在一个超大文件的写入里（让不出事件循环），或控制口
      // 还没建立。等 10 秒仍未回话才强制结束；此时暂存交由重试清理兜底。
      watchdog = Timer(const Duration(seconds: 10), () {
        if (done.isCompleted) return;
        killed = true;
        isolate.kill(priority: Isolate.immediate);
        done.complete(<String, Object?>{'ok': false, 'cancelled': true});
      });
    }

    // 进度只在每 4 个文件来时响一次，写一个 4GB 的 system.img 期间一条都
    // 没有，所以取消不能只挂在进度回调上。
    final poll = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (done.isCompleted) return;
      if (isCancelled?.call() == true || _cancelled) requestCancel();
    });

    final sub = receive.listen((message) {
      if (message is Map) {
        final port = message['control'];
        if (port is SendPort) {
          workerControl = port;
          return;
        }
        if (message['stage'] != null) {
          onStage?.call('正在准备环境模板…');
          return;
        }
        if (!done.isCompleted) done.complete(message.cast<String, Object?>());
        isolate.kill(priority: Isolate.beforeNextEvent);
        return;
      }
      if (message is List) {
        final progressed = message[0] as int;
        final total = message[1] as int;
        onProgress?.call(progressed, total);
        if (isCancelled?.call() == true || _cancelled) requestCancel();
      }
    });

    Map<String, Object?> result;
    try {
      result = await done.future;
    } finally {
      poll.cancel();
      watchdog?.cancel();
      await sub.cancel();
      receive.close();
      if (!killed) isolate.kill(priority: Isolate.beforeNextEvent);
    }

    if (result['ok'] != true) {
      await _deleteStagingQuietly();
      if (result['cancelled'] == true) throw const TvBoxInstallCancelled();
      throw TvBoxHostException('${result['error'] ?? '安装失败'}');
    }
    final rawManifest = result['manifest'];
    if (rawManifest is! String) {
      await _deleteStagingQuietly();
      throw const TvBoxHostException('插件清单格式不正确');
    }
    final TvBoxManifest manifest;
    try {
      manifest = TvBoxManifest.fromJson(
        jsonDecode(rawManifest) as Map<String, dynamic>,
      );
    } on Object {
      await _deleteStagingQuietly();
      throw const TvBoxHostException('插件清单格式不正确');
    }

    _writeAvdIni();
    probeInstalled();
    return manifest;
  }

  /// 后台 isolate 失败/取消后清掉暂存目录，避免半安装态占几十 GB。
  ///
  /// 重试是必要的：协作取消时句柄已由 worker 关掉，第一次就能删；但走
  /// watchdog 强制结束的那条路上，Windows 可能还没回收句柄，第一次会失败。
  Future<void> _deleteStagingQuietly() async {
    final staging = Directory(paths.stagingDir);
    for (var attempt = 0; attempt < 5; attempt++) {
      if (!staging.existsSync()) return;
      try {
        staging.deleteSync(recursive: true);
        return;
      } on Object {
        // 删不掉只影响磁盘占用，不影响状态正确性。
        if (attempt == 4) return;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
  }

  /// 清理 AVD 目录里上次异常退出残留的锁文件。emulator 见到这些锁会
  /// 认为同一 AVD 已有实例在跑（"Running multiple emulators with the same
  /// AVD"）而直接退出。只在确认没有在线实例（[_isEmulatorOnline] 为 false）
  /// 时调用，因此此时锁必然是上次异常退出留下的，删掉是安全的。
  void _clearStaleAvdLocks() {
    final avd = Directory(p.join(paths.avdDir, '${paths.avdName}.avd'));
    if (!avd.existsSync()) return;
    for (final name in const [
      'multiinstance.lock',
      'hardware-qemu.ini.lock',
    ]) {
      final entity = FileSystemEntity.typeSync(p.join(avd.path, name));
      if (entity == FileSystemEntityType.notFound) continue;
      try {
        // hardware-qemu.ini.lock 在某些 Windows 上表现为目录，故用通用删除。
        if (entity == FileSystemEntityType.directory) {
          Directory(p.join(avd.path, name)).deleteSync(recursive: true);
        } else {
          File(p.join(avd.path, name)).deleteSync();
        }
      } on Object {
        // 删不掉就算了，emulator 自己会报错，不阻断启动尝试。
      }
    }
  }

  /// 把 AVD 的 <avdName>.ini 写成绝对路径。模板里的 ini 只有占位，因为
  /// 数据目录由应用决定；emulator 按 ANDROID_AVD_HOME 找到这个 ini 后，
  /// 用 path 字段定位 AVD 目录。注意这里只改 ini 元数据，不碰 .avd 内容。
  void _writeAvdIni() {
    final avdHome = Directory(paths.avdDir)..createSync(recursive: true);
    File(p.join(avdHome.path, '${paths.avdName}.ini')).writeAsStringSync(
      'avd.ini.encoding=UTF-8\n'
      'path=${avdHome.path}${p.separator}${paths.avdName}.avd\n'
      'target=android-34\n',
    );
    // emulator 校验 SDK root（<engineRoot>/sdk）时必须存在 platforms/ 子目录，
    // 否则 PANIC "Broken AVD system path"。旧插件包可能没有，安装时补建。
    Directory(p.join(paths.sdkDir, 'platforms')).createSync(recursive: true);
  }

  /// 卸载：只删引擎与暂存；[TvBoxPaths.dataRoot] 里的 AVD 是用户数据，
  /// 故意保留——重新导入插件后源配置与登录信息仍在。
  void uninstall() {
    if (paths.engineRoot.existsSync()) {
      paths.engineRoot.deleteSync(recursive: true);
    }
    final staging = Directory(paths.stagingDir);
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    _emit(const TvBoxStatus(phase: TvBoxPhase.notInstalled));
  }

  // -------------------------------------------------------------------------
  // Token
  // -------------------------------------------------------------------------

  /// 宿主 token：必须是 `[a-f0-9]{64}`，**只存在内存里，绝不落盘**。
  ///
  /// 原版就是这么做的（实测 BieCuiLe 的 `shared_preferences.json` 和
  /// `com.langhuan.tv` 的数据目录里都没有 token）：客户端每次启动生成一个，
  /// 经 `am start --es desktop_host_token` 交给宿主，宿主只认最后一次传入的
  /// 那个，`onNewIntent` 即时更新。
  ///
  /// 落盘没有收益却有实打实的暴露面——它是调用宿主任意 spider 的 bearer
  /// 凭证，明文躺在用户数据目录里，同一 Windows 用户下的任何进程、备份/
  /// 同步工具、崩溃转储都能读到。所以这里不写文件，也让「重连旧 guest」走
  /// `am start` 重新递交（[_start] 每次都会发），而不是靠读盘恢复。
  ///
  /// 同一个实例内 token 稳定：`am start` 传的和 [jarHost] 用的必然是同一个值。
  String token() {
    final cached = _token;
    if (cached != null) return cached;
    final normalized = _random().toLowerCase();
    if (!_tokenValid(normalized)) {
      throw const TvBoxHostException('生成的宿主 token 不符合协议（需 64 位十六进制）');
    }
    _token = normalized;
    return normalized;
  }

  String? _token;

  static bool _tokenValid(String t) =>
      RegExp(r'^[a-f0-9]{64}$').hasMatch(t);

  /// A jar host that drives spiders over the host's RPC (10079), for the
  /// desktop build to hand to [ScriptRuntime.hostFactory].
  ///
  /// This is the **own**-guest path only: the guest process and its token are
  /// this class's own, so `start()` has already forwarded 10079 and [token] is
  /// the same secret the `am start` passed in — the returned host needs nothing
  /// else. Jars are staged into the guest by a [JarStager] built on the same
  /// adb runner and the same [hostPackageName], so a push never races the
  /// process that owns the forward.
  ///
  /// There is deliberately no *attached* variant here: driving 原版 BieCuiLe's
  /// `com.langhuan.tv` guest would need a token we never generated, so that
  /// mode is out of scope. If it is ever added, it belongs in a separate
  /// session type rather than being inferred from this method's return value.
  SourceHost jarHost() {
    return RemoteJarHost(
      rpcUri: Uri.parse('http://127.0.0.1:10079/rpc'),
      token: token(),
      reAuthorize: _reauthorizeHostToken,
      jarPathFor: (address) => JarStager(
        adb: (args) async => _adbRunner(args),
        hostPackage: hostPackageName,
      ).stage(address),
    );
  }

  /// Hands the in-memory token to the already-running guest again.
  ///
  /// The host keeps only the token of the last `am start` (`onNewIntent`
  /// replaces it even when the activity is already in front, which is why the
  /// stock "Activity not started" warning is the expected reply). Because we
  /// stopped persisting the token, a client that restarted has a new one while
  /// the guest still honours the old one — every RPC then answers 403.
  ///
  /// Re-delivering ours settles that without a full compat-environment restart.
  /// This is safe **only** for the guest we started ourselves; a guest owned by
  /// another client would have its token hijacked, which is why the own-only
  /// [jarHost] is the only place that wires this in.
  Future<String?> _reauthorizeHostToken() async {
    try {
      final fresh = token();
      await _runAdb(
        <String>[
          'shell', 'am', 'start',
          '-n', '$hostPackageName/.DesktopHostActivity',
          '--es', 'desktop_host_token', fresh,
        ],
        env: _engineEnv(),
      );
      return fresh;
    } on Object catch (e) {
      debugPrint('LcbTvBox: re-authorizing the host token failed: $e');
      return null;
    }
  }

  // -------------------------------------------------------------------------
  // 宿主 apk 是否需要重装
  // -------------------------------------------------------------------------

  /// apk 指纹，沿用原版 host-version 的思路：bytes:mtime。
  /// 读不到返回 null，调用方据此判定为「需要重装」。
  String? _hostApkFingerprint() {
    try {
      final file = File(paths.apkPath);
      if (!file.existsSync()) return null;
      final st = file.statSync();
      return '${st.size}:${st.modified.microsecondsSinceEpoch}';
    } on Object {
      return null;
    }
  }

  String? _readHostStamp() {
    try {
      final file = File(paths.hostStampFile);
      if (!file.existsSync()) return null;
      return file.readAsStringSync().trim();
    } on Object {
      return null;
    }
  }

  void _writeHostStamp(String stamp) {
    try {
      final file = File(paths.hostStampFile);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(stamp);
    } on Object {
      // 指纹落盘失败只会导致下次多装一次，不影响功能。
    }
  }

  /// guest 里是否真的装着宿主包。用 `pm path` 而不只信本地标记——
  /// 这正是原版的坑：标记还在、userdata 被清导致包没了，仍误判已装。
  Future<bool> _isHostPackageInstalled(Map<String, String> env) async {
    try {
      final out = await _adbRunner(
        <String>['shell', 'pm', 'path', hostPackageName],
        environment: env,
      );
      // pm path 命中时输出形如 package:/data/app/.../base.apk
      return out.trim().isNotEmpty;
    } on Object {
      // 命令失败（包不存在时 adb 返回非 0）一律视为未安装。
      return false;
    }
  }

  /// 确保 guest 里的宿主 apk 就位。跳过安装的双条件（缺一不可）：
  ///  1. [TvBoxPaths.apkPath] 的指纹与上次成功安装时一致（apk 没换）；
  ///  2. guest 里 pm path 真能查到包（AVD 数据没被清）。
  /// 任一不满足就走 `adb install -r`，成功后刷新指纹。
  Future<void> _ensureHostApk(
    Map<String, String> env, {
    void Function(String)? onStage,
  }) async {
    final fingerprint = _hostApkFingerprint();
    final saved = _readHostStamp();
    final canSkip = fingerprint != null &&
        saved == fingerprint &&
        await _isHostPackageInstalled(env);

    if (canSkip) return;

    onStage?.call('正在安装兼容宿主…');
    await _runAdb(<String>['install', '-r', paths.apkPath], env: env);
    if (fingerprint != null) _writeHostStamp(fingerprint);
  }

  // -------------------------------------------------------------------------
  // 生命周期
  // -------------------------------------------------------------------------

  /// 引擎子进程共用的环境变量：把 SDK/AVD 指向插件引擎与用户数据目录。
  Map<String, String> _engineEnv() => <String, String>{
        'ANDROID_AVD_HOME': paths.avdDir,
        'ANDROID_HOME': paths.sdkDir,
        'ANDROID_SDK_ROOT': paths.sdkDir,
      };

  /// 环境已在运行时「重新打开源配置窗口」：只重拉 scrcpy 投屏进程，
  /// 不碰 emulator / boot / install / am start / forward，避免重走整条链路、
  /// 弹出全阶段通知。非 running 态调用无意义，直接抛异常让调用方走 start()。
  ///
  /// 先关闭可能仍在的旧 scrcpy 窗口进程，再起一个新的；scrcpy 失败不阻断
  /// 环境本身（与 start() 里的策略一致），但仍需让调用方知道窗口没开出来。
  Future<void> openConfigWindow() async {
    if (_status.phase != TvBoxPhase.running) {
      throw const TvBoxHostException('兼容环境未在运行，无法打开源配置窗口');
    }
    try {
      _scrcpy?.kill();
    } on Object {
      // 旧窗口可能已被用户关闭，ignore
    }
    _scrcpy = null;
    await _startScrcpy(_engineEnv());
    if (_scrcpy == null) {
      throw const TvBoxHostException('源配置窗口打开失败，但兼容环境仍在运行');
    }
  }

  /// 启动整条链路。失败时抛 [TvBoxHostException] 并置 failed 状态。
  ///
  /// 一次启动只对应一个 emulator。设置页那一行没有防抖，连点两下就会起两个
  /// emulator 抢同一个 AVD：第二个在 AVD 锁上直接失败，第一个变成没人引用
  /// 的孤儿（既 stop 不到，也确认不了它是否起好了）。第二次点击挂在同一次
  /// 启动上，两个调用拿到同一个结果。
  Future<void> start({
    void Function(String stage)? onStage,
    // 精简 AVD 首启实测 67s（本机），低端机留足余量，避免原版式的假死超时。
    Duration bootTimeout = const Duration(seconds: 240),
    Duration portTimeout = const Duration(seconds: 30),
  }) {
    final inFlight = _starting;
    if (inFlight != null) return inFlight;
    // 清空必须在赋值之后异步发生：`_start` 可能同步就抛（未安装），那时的
    // 清空会先执行、再被 `??=` 写回一个已失败的 future，按钮就永久卡住了。
    final run = _start(
      onStage: onStage,
      bootTimeout: bootTimeout,
      portTimeout: portTimeout,
    ).whenComplete(() => _starting = null);
    _starting = run;
    return run;
  }

  /// The start currently in flight, or null. Cleared by [start] when it ends.
  Future<void>? _starting;

  Future<void> _start({
    void Function(String stage)? onStage,
    Duration bootTimeout = const Duration(seconds: 240),
    Duration portTimeout = const Duration(seconds: 30),
    bool retryOnStaleEmulator = true,
  }) async {
    if (!paths.isInstalled) {
      throw const TvBoxHostException('TVBox 环境插件未安装');
    }
    _emit(TvBoxStatus(
      phase: TvBoxPhase.starting,
      version: _readVersion(),
      message: '正在启动…',
    ));

    // token 不再落盘，旧版本留下的明文文件在这里一次性擦掉，失败不阻断。
    _purgeLegacyTokenFile();

    // SDK root 指向插件里的 sdk/，与用户数据目录无关——这正是插件能
    // 热升级而数据不丢的根基。env 构造与 openConfigWindow() 共用。
    final env = _engineEnv();

    try {
      // 0) 宿主 apk 跟客户端走、不在插件里：缺了就是客户端安装不完整。
      // 在起 emulator 之前就拦下，不必白等 60–240s 的 boot 之后才在
      // adb install 上看到一句 `failed to stat`；错误里直接给出该放哪。
      if (!File(paths.apkPath).existsSync()) {
        throw TvBoxHostException(
          '缺少兼容宿主 apk：${paths.apkPath}\n'
          '它随客户端安装包一起分发，重装客户端即可恢复',
        );
      }

      // 1) emulator（后台、-no-window、软件渲染，避免原版 -gpu host 的死结）。
      // 客户端热重启后，上一会话拉起的 emulator 可能还活着：它的 qemu 占着
      // 5568、AVD 锁也还在。此时再起一个只会因 AVD 锁失败或留下两个实例，
      // 直接复用已在线的那台。只有确认没有在线实例时才清残留锁并新建。
      final reusingEmulator = await _isEmulatorOnline(env);
      onStage?.call('正在启动 Android 兼容环境…');
      if (reusingEmulator) {
        debugPrint('TvBox: reusing running emulator $_adbSerial');
      } else {
        _clearStaleAvdLocks();
        _emulator = await _startProcess(
          paths.emulatorExe,
          <String>[
            '-avd', paths.avdName,
            '-port', '5568',
            '-no-window',
            '-no-audio',
            '-no-boot-anim',
            '-gpu', 'swiftshader_indirect',
            '-no-snapshot-load',
            '-no-snapshot-save',
          ],
          workingDirectory: paths.emulatorDir,
          environment: env,
        );
        // 立即接管 emulator 输出：持续 drain 管道（避免缓冲区满导致卡死）+ 落盘，
        // 这样卡在任何阶段都能从 emulator.log 看到报错原文。不 await：
        // 捕获器内部对流的 listen 是同步注册的，await 它等于等进程退出。
        // 截断旧日志，只保留本次启动。用 writeAsString 覆盖而非 delete：
        // 上次启动的 sink 可能仍持有文件句柄，Windows 上 delete 会失败。
        try {
          File(paths.emulatorLogFile).writeAsStringSync('');
        } on Object {
          // 截不断也不影响启动，顶多日志叠加。
        }
        unawaited(_captureOutput(_emulator!, paths.emulatorLogFile, 'emulator'));
      }

      // 2) 等 boot_completed=1。
      onStage?.call('正在等待环境就绪…');
      await _waitForBoot(timeout: bootTimeout);

      // 2.5) adbd 提权到 root：jar 投递要 chown/chmod 400/读宿主应用私有
      // 目录的 uid，这些在 shell（uid 2000）下全部 Permission denied，而宿主
      // 包不可调试、run-as 也不可用，所以唯一的通道就是 root adbd。boot 后
      // 立刻做，让后面装 apk、am start、forward 以及后续 JarStager 全程都在
      // root 下跑。
      await _ensureAdbdRoot();

      // 3) 宿主 apk：客户端带来的 apk 没变、且 guest 里确实装着，就跳过
      // 重装。双条件缺一不可——只看本地指纹会踩原版的坑（标记在、包被清掉）。
      await _ensureHostApk(env, onStage: onStage);

      // 4) 带 token 起 DesktopHostActivity。
      //
      // 先 force-stop 再启动：兼容宿主按 key 缓存已加载的爬虫实例，上一会话
      // 里坏掉的实例（热重启/换 jar 后 init 到空对象）会一直留在宿主进程内存
      // 里，复用仍在运行的 guest 时同一个 key 永远只回空。重启宿主进程把这
      // 些会话级缓存清干净，再带本次 token 打开 Activity。
      onStage?.call('正在打开兼容宿主…');
      try {
        await _runAdb(
          <String>['shell', 'am', 'force-stop', hostPackageName],
          env: env,
        );
      } on Object catch (e) {
        debugPrint('TvBox: force-stop host before start failed (non-fatal): $e');
      }
      await _runAdb(<String>[
        'shell', 'am', 'start',
        '-n', '$hostPackageName/.DesktopHostActivity',
        '--es', 'desktop_host_token', token(),
      ], env: env);

      // 5) forward 9978（播放代理）与 10079（RPC）。原版 BieCuiLe 客户端
      // 二进制里 `tcp:10079` 是写死字面量，jar 源走 `POST /rpc` + x-host-token。
      onStage?.call('正在连接片源中转…');
      await _ensureForwards(env);

      // 6) 探活：**两个**端口都要通才算就绪。
      //
      // 只等 9978 是原版的判定，代价是 jar 源会被判成「环境好了」却还打不
      // 通：9978 与 10079 是两个独立的监听器，长在同一个宿主进程里但起来
      // 有先后。宿主冷启动时（换掉 `data/tvbox-host.apk` 后 `adb install -r`
      // 会杀掉宿主进程，下一次启动就是冷的），RPC 口要晚几秒才 bind，此时
      // 客户端已经拿 running 状态去打 jar 调用，得到「连不上兼容宿主」；
      // 而页面把失败按页缓存、不会自己重试，表现就是「所有网盘源都加载不
      // 出来」，只有重新导入源（重新触发一次加载）才恢复。
      const readyPorts = <int, String>{
        9978: '播放代理 9978',
        10079: 'jar 中转 10079',
      };
      // 两个端口共享同一份等待预算：就绪是「整个宿主起来」这一件事，不该
      // 因为中间多等一个端口就让失败路径的时长翻倍。
      final readyBy = DateTime.now().add(portTimeout);
      String? unavailable;
      for (final MapEntry(key: port, value: label) in readyPorts.entries) {
        if (!await _waitForPort(port, readyBy)) {
          unavailable = label;
          break;
        }
      }

      // 复用的旧模拟器可能是上一次会话/在线升级前留下的异常实例：boot、
      // adb install、am start、forward 全都会「成功」，唯独 guest 里的宿主
      // 进程起不来、9978 永远不监听。此时每次重试都会再次复用同一台，表现
      // 成「升级后再也起不来」。自动收掉它再冷启动重试一次，把这条路封死。
      if (unavailable != null && reusingEmulator && retryOnStaleEmulator) {
        debugPrint(
          'TvBox: reused emulator never became ready ($unavailable); '
          'restarting it cold once',
        );
        onStage?.call('正在重新启动 Android 兼容环境…');
        await _killReusedEmulator(env);
        return _start(
          onStage: onStage,
          bootTimeout: bootTimeout,
          portTimeout: portTimeout,
          retryOnStaleEmulator: false,
        );
      }
      if (unavailable != null) {
        throw TvBoxHostException('兼容环境端口暂不可用（$unavailable 未就绪）');
      }

      // 7) 后台宿主就绪即完成。这里刻意不拉 scrcpy 窗口：自动启动只要求
      // 宿主在后台跑起来，弹窗必须由用户手动点「打开源配置窗口」触发。
      // 唯一开窗入口是 openConfigWindow()，经 TvBoxController.openWindow()
      // 暴露给那个手动按钮。
      _emit(TvBoxStatus(
        phase: TvBoxPhase.running,
        version: _readVersion(),
      ));
    } on TvBoxHostException catch (e) {
      // 关键：任何已知失败都要落 failed 态，绝不能卡在 starting（原版就是
      // 因为超时后状态机不归位，按钮永久变灰、无法关闭）。
      _emit(TvBoxStatus(
        phase: TvBoxPhase.failed,
        version: _readVersion(),
        message: e.message,
      ));
      rethrow;
    } on Object catch (e) {
      _emit(TvBoxStatus(
        phase: TvBoxPhase.failed,
        version: _readVersion(),
        message: e.toString(),
      ));
      throw TvBoxHostException(e.toString());
    }
  }

  /// `adb devices` 里是否已经有 [TvBoxHost._adbSerial] 这台模拟器。
  ///
  /// 只看设备序列号是否出现（`device` / `offline` 都算）：它们都意味着
  /// emulator 进程仍活着并占着 5568 与 AVD 锁，再起一个必然冲突。`device`
  /// 但尚未 boot 完成时由后面的 [_waitForBoot] 继续等；`offline` 时后续
  /// adb 命令会暂时失败，也在等待/重试路径里自愈。
  Future<bool> _isEmulatorOnline(Map<String, String> env) async {
    try {
      final out = await _adbRunner(<String>['devices'], environment: env);
      for (final line in const LineSplitter().convert(out)) {
        final fields = line.trim().split(RegExp(r'\s+'));
        if (fields.isNotEmpty && fields.first == _adbSerial) return true;
      }
    } on Object catch (e) {
      debugPrint('TvBox: probing running emulator failed (non-fatal): $e');
    }
    return false;
  }

  Future<void> _waitForBoot({required Duration timeout}) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final result = await _readBootProp();
      if (result?.trim() == '1') return;
      await _sleep(const Duration(seconds: 2));
    }
    throw const TvBoxHostException('Android 兼容环境启动超时');
  }

  /// 轮询 [port] 直到可达或 [deadline] 到点。调用方给截止时间而不是时长，
  /// 这样多个端口共用一份预算（见 `_start` 的就绪判定）。
  ///
  /// 先探一次再看预算：预算可能已被前一个端口吃掉（或本来就给定得很短），
  /// 若直接按 deadline 判超时，会一次都不探就报「9978 未就绪」，既指错了
  /// 端口，也让「到底是哪个端口没起来」无从判断。
  Future<bool> _waitForPort(int port, DateTime deadline) async {
    while (true) {
      if (await _probePort(port)) return true;
      if (!DateTime.now().isBefore(deadline)) return false;
      await _sleep(const Duration(seconds: 1));
    }
  }

  /// 收掉一台被复用的旧模拟器，等它真正从 `adb devices` 消失再返回。
  ///
  /// 复用实例没有本进程的 [Process] 句柄，只能走模拟器控制台 `emu kill`；
  /// 不确认它退出就立刻冷启动，会撞上 5568 与 AVD 锁。失败不抛——后面
  /// 冷启动仍会再探一次在线状态，最坏只是在原地失败。
  Future<void> _killReusedEmulator(Map<String, String> env) async {
    try {
      await _runAdb(<String>['emu', 'kill'], env: env);
    } on Object catch (e) {
      debugPrint('TvBox: emu kill failed (non-fatal): $e');
    }
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      if (!await _isEmulatorOnline(env)) break;
      await _sleep(const Duration(milliseconds: 300));
    }
    // 旧实例的 forward 规则指向已经不存在的 guest 端口；先撤掉，避免
    // 冷启动后的探活打到旧规则上。
    await _removeForwards();
  }

  Future<void> _runAdb(List<String> args, {Map<String, String>? env}) async {
    await _adbRunner(args, environment: env);
  }

  /// 本机 → guest 的两个转发口：9978 播放代理、10079 jar 中转。
  ///
  /// 两个端口号在客户端二进制（`tcp:10079` 是写死字面量）与 guest 侧的监
  /// 听代码里各存一份，所以这里不能"换个空闲端口"，只能守住原值。
  static const List<int> _forwardedPorts = <int>[9978, 10079];

  /// 建立两个 forward，并把"本机端口已被占用"这类失败自己救一次。
  ///
  /// `adb forward` 会在本机 bind 一个 127.0.0.1 监听器，端口被别人占着时直
  /// 接失败（`cannot bind to 127.0.0.1:9978 (10048)`，10048 就是
  /// WSAEADDRINUSE），整个启动流程死在第 5 步——这正是「升级之后环境起不
  /// 来」最常见的形态。两种成因都能自救，所以先救再报：
  ///
  /// 1. 上一次的 forward 规则可能还挂在 adb server 里（客户端被升级强杀，
  ///    server 是独立常驻进程，规则跟着活下来）。先撤掉再建，最省事；
  /// 2. 仍失败就 kill-server / start-server 重建 adb：陈旧的本机监听与残留
  ///    规则都长在旧 server 上，重建即放掉；
  /// 3. 三次都失败才抛，并带上原始 adb 报错，指向"谁占着端口"。
  ///
  /// 第 1 步无条件先做（不是只在失败后做）：残留规则会让新会话的 forward
  /// 指向一个已经不存在的 guest 端口，探活阶段才炸，报错指向不了根因。
  Future<void> _ensureForwards(Map<String, String> env) async {
    await _removeForwards();
    try {
      await _addForwards(env);
      return;
    } on Object catch (first) {
      debugPrint('TvBox: forward failed, rebuilding adb server: $first');
      await _restartAdbServer(env);
      try {
        await _addForwards(env);
        return;
      } on Object catch (second) {
        throw TvBoxHostException(
          '端口转发失败（${_forwardedPorts.join(' / ')}）：$second\n'
          '若有其他 TVBox、投屏或调试工具占着这两个端口，关掉它们再试一次；'
          '刚升级完不着急的话，等一两分钟让上一次的连接彻底释放也通常能恢复。',
        );
      }
    }
  }

  Future<void> _addForwards(Map<String, String> env) async {
    for (final port in _forwardedPorts) {
      await _runAdb(
        <String>['forward', 'tcp:$port', 'tcp:$port'],
        env: env,
      );
    }
  }

  /// 撤掉本 server 上同名的 forward 规则。本来就没有时 adb 会报错，忽略。
  Future<void> _removeForwards() async {
    for (final port in _forwardedPorts) {
      try {
        await _runAdb(<String>['forward', '--remove', 'tcp:$port']);
      } on Object {
        // 没有这条规则，正是常态。
      }
    }
  }

  /// 重建本机 adb server，并等它重新认回 emulator。
  ///
  /// kill-server 作用于本地 server，与具体设备无关，`-s` 会被忽略；
  /// [_defaultAdbRunner] 固定带 `-s`，不值得为这两条命令分叉一个 runner。
  Future<void> _restartAdbServer(Map<String, String> env) async {
    for (final command in <String>['kill-server', 'start-server']) {
      try {
        await _runAdb(<String>[command], env: env);
      } on Object catch (e) {
        debugPrint('TvBox: adb $command failed (non-fatal): $e');
      }
    }
    // server 重建后设备列表要几秒才回来，这期间 `-s emulator-5568` 会报
    // device not found；不先等一手，重试的 forward 会以更误导的原因失败。
    await _waitForDevice(env, timeout: const Duration(seconds: 15));
  }

  /// 轮询 `adb devices` 直到 emulator 回到列表里。超时不抛——真正的判定交给
  /// 后面的 forward 重试，那里才拿得到能读懂的错误。
  Future<void> _waitForDevice(
    Map<String, String> env, {
    required Duration timeout,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      try {
        final out = await _adbRunner(<String>['devices'], environment: env);
        if (out.contains(_adbSerial)) return;
      } on Object {
        // server 刚起来时第一次查询可能失败，继续轮询。
      }
      if (!DateTime.now().isBefore(deadline)) return;
      await _sleep(const Duration(milliseconds: 300));
    }
  }

  /// 擦掉旧版本留在数据目录里的明文 token（[TvBoxPaths.legacyTokenFile]）。
  ///
  /// 升级上来的用户那里这个文件还在，而它现在是**无用**的凭证（token 改成
  /// 每次启动重新生成），留着只会扩大暴露面。删失败不影响启动：那个文件
  /// 不再被任何代码读取。
  void _purgeLegacyTokenFile() {
    try {
      final file = File(paths.legacyTokenFile);
      if (file.existsSync()) {
        file.deleteSync();
        debugPrint('TvBox: removed legacy plaintext token');
      }
    } on Object catch (e) {
      debugPrint('TvBox: legacy token purge failed (non-fatal): $e');
    }
  }

  /// 把 guest 的 adbd 提权到 root，供 jar 投递（chown/chmod 400/读 uid）用。
  ///
  /// `adb root` 会重启 adbd，成功与否看返回文本；失败不是致命的（部分
  /// userdebug 镜像不允许 root），这里只警告不抛，真正的失败会由 JarStager
  /// 在读到 uid=0 时给出更贴近现场的错误。
  Future<void> _ensureAdbdRoot() async {
    try {
      final out = await _adbRunner(<String>['root']);
      debugPrint('TvBox adbd root: ${out.trim()}');
    } on Object catch (e) {
      debugPrint('TvBox adbd root failed (non-fatal): $e');
    }
  }

  /// getprop 在 boot 早期会短暂失败，这里吞掉异常让轮询继续。
  Future<String?> _readBootProp() async {
    try {
      return await _adbRunner(
        <String>['shell', 'getprop', 'sys.boot_completed'],
      );
    } on Object {
      return null;
    }
  }

  Future<void> _startScrcpy(Map<String, String> env) async {
    try {
      _scrcpy = await _startProcess(
        paths.scrcpyExe,
        <String>[
          '-s', 'emulator-5568',
          '--window-title', 'LaiCuiBa TVBox - Source configuration',
          // 固定为设备宽度的一半（960），高度按 16:9 自动算是 540，与原版兼容环境窗口一致。
          '--window-width=960',
        ],
        workingDirectory: paths.scrcpyDir,
        environment: env,
      );
    } on Object {
      // 投屏失败不阻断环境：用户仍能通过已就绪的 9978 使用源。
      _scrcpy = null;
    }
  }

  /// 停止环境：关 scrcpy、撤 forward、杀 emulator（含复用/遗留的实例）。
  Future<void> stop() async {
    _emit(TvBoxStatus(
      phase: TvBoxPhase.stopping,
      version: _readVersion(),
      message: '正在停止…',
    ));
    try {
      _scrcpy?.kill();
    } on Object {
      // ignore
    }
    _scrcpy = null;
    try {
      await _adbRunner(<String>['forward', '--remove', 'tcp:9978']);
    } on Object {
      // ignore
    }
    try {
      await _adbRunner(<String>['forward', '--remove', 'tcp:10079']);
    } on Object {
      // ignore
    }
    final env = _engineEnv();
    final emulator = _emulator;
    if (emulator != null) {
      try {
        // 杀整棵进程树，连同 emulator spawn 的 qemu 子进程一起清理，
        // 避免孤儿 qemu 残留死占 5568（关开关/停止后 adb 仍连得到的假象）。
        await _killTree(emulator.pid);
      } on Object {
        // kill 失败时兜底直接杀父进程。
        try {
          emulator.kill();
        } on Object {
          // ignore
        }
      }
    }
    _emulator = null;
    // 复用上一会话的 emulator 时本实例没有它的进程句柄（_emulator 为 null），
    // 只能通过模拟器控制台把它连同 qemu 子进程一起结束，避免遗留进程继续
    // 占着 5568 与 AVD 锁。本实例刚杀过进程树时也顺带收一次尾，失败无妨。
    try {
      if (emulator != null || await _isEmulatorOnline(env)) {
        await _runAdb(<String>['emu', 'kill'], env: env);
      }
    } on Object {
      // 环境已退出 / 没有遗留实例，ignore。
    }
    _emit(TvBoxStatus(phase: TvBoxPhase.installed, version: _readVersion()));
  }
}

/// token 随机源；测试可注入固定值。
typedef RandomSource = String Function();

String defaultRandomSource() {
  final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  return hex.encode(bytes);
}

const HexEncoder hex = HexEncoder();

/// 极简十六进制编码器，避免额外依赖。
class HexEncoder {
  const HexEncoder();
  static const _digits = '0123456789abcdef';
  String encode(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(_digits[(b >> 4) & 0xf]);
      sb.write(_digits[b & 0xf]);
    }
    return sb.toString();
  }
}
