import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/tvbox_controller.dart';
import 'package:lai_cui_ba/services/tvbox_host.dart';

/// 记录 start 调用、且不碰真实进程的假宿主。isInstalled 仍由磁盘文件决定，
/// 所以测试只需按 case 把「已安装」所需的几个文件造出来。
class _RecordingHost extends TvBoxHost {
  _RecordingHost({
    required super.paths,
    this.startThrows = false,
  });

  final bool startThrows;
  int startCalls = 0;
  int stopCalls = 0;
  int openWindowCalls = 0;
  TvBoxStatus? _forcedStatus;

  @override
  TvBoxStatus get status => _forcedStatus ?? super.status;

  @override
  Future<void> start({
    void Function(String)? onStage,
    Duration bootTimeout = const Duration(seconds: 240),
    Duration portTimeout = const Duration(seconds: 30),
  }) async {
    startCalls++;
    if (startThrows) throw const TvBoxHostException('fake boot failure');
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> openConfigWindow() async {
    openWindowCalls++;
  }

  /// 让 current.isReady 为真，模拟"环境正在运行"。
  void markRunning() => _forcedStatus = const TvBoxStatus(phase: TvBoxPhase.running);
}

TvBoxPaths _paths(Directory root) => TvBoxPaths(
      rootOverride: Directory('${root.path}/engine'),
      dataRootOverride: Directory('${root.path}/data'),
      bundleRootOverride: Directory('${root.path}/bundle'),
    );

/// 造出让 TvBoxPaths.isInstalled 为 true 的最小文件集合。
void _makeInstalled(Directory root) {
  final paths = _paths(root);
  File(paths.emulatorExe).createSync(recursive: true);
  File(paths.adbExe).createSync(recursive: true);
  File(paths.apkPath).createSync(recursive: true);
  Directory('${paths.avdDir}/${paths.avdName}.avd')
      .createSync(recursive: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('shouldAutostartTvBox 决策', () {
    const installed = true;

    test('开关关闭时一律不启动', () {
      for (final phase in TvBoxPhase.values) {
        expect(
          shouldAutostartTvBox(
            enabled: false,
            installed: installed,
            phase: phase,
          ),
          isFalse,
          reason: 'phase=$phase',
        );
      }
    });

    test('插件未安装时不启动', () {
      for (final phase in TvBoxPhase.values) {
        expect(
          shouldAutostartTvBox(
            enabled: true,
            installed: false,
            phase: phase,
          ),
          isFalse,
          reason: 'phase=$phase',
        );
      }
    });

    test('已安装 / 失败 / 未探测态允许启动', () {
      for (final phase in [
        TvBoxPhase.notInstalled,
        TvBoxPhase.installed,
        TvBoxPhase.failed,
      ]) {
        expect(
          shouldAutostartTvBox(
            enabled: true,
            installed: installed,
            phase: phase,
          ),
          isTrue,
          reason: 'phase=$phase',
        );
      }
    });

    test('运行或动作中不重复拉起', () {
      for (final phase in [
        TvBoxPhase.running,
        TvBoxPhase.starting,
        TvBoxPhase.stopping,
      ]) {
        expect(
          shouldAutostartTvBox(
            enabled: true,
            installed: installed,
            phase: phase,
          ),
          isFalse,
          reason: 'phase=$phase',
        );
      }
    });
  });

  group('自动启动偏好跨会话持久化', () {
    test('关闭(false)经 toJson/fromJson 往返后仍为 false', () {
      final settings = AppSettings.fromJson(<String, dynamic>{
        tvboxAutostartKey: false,
      });
      final roundTripped = AppSettings.fromJson(settings.toJson());
      expect(roundTripped.extra[tvboxAutostartKey], isFalse);
    });

    test('未写入时 extra 缺省读取走默认开启(true)', () {
      final settings = AppSettings.fromJson(const <String, dynamic>{});
      final enabled = settings.extra[tvboxAutostartKey] as bool? ?? true;
      expect(enabled, isTrue);
    });
  });

  group('TvBoxController.autostartIfEnabled', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('lcb_autostart_');
    });

    tearDown(() {
      root.deleteSync(recursive: true);
    });

    test('未安装时不调用 start', () async {
      final host = _RecordingHost(paths: _paths(root));
      final c = TvBoxController(host: host);
      final didStart = await c.autostartIfEnabled(enabled: true);
      expect(didStart, isFalse);
      expect(host.startCalls, 0);
    });

    test('开关关闭时不调用 start', () async {
      _makeInstalled(root);
      final host = _RecordingHost(paths: _paths(root));
      final c = TvBoxController(host: host);
      final didStart = await c.autostartIfEnabled(enabled: false);
      expect(didStart, isFalse);
      expect(host.startCalls, 0);
    });

    test('已安装且开启时发起启动', () async {
      _makeInstalled(root);
      final host = _RecordingHost(paths: _paths(root));
      final c = TvBoxController(host: host);
      final didStart = await c.autostartIfEnabled(enabled: true);
      expect(didStart, isTrue);
      expect(host.startCalls, 1);
      // 自动启动只拉后台宿主，绝不弹「源配置窗口」——那是手动入口的事。
      expect(host.openWindowCalls, 0);
      expect(c.current.phase, TvBoxPhase.installed);
    });

    test('启动失败被吞掉，不抛异常到启动流程', () async {
      _makeInstalled(root);
      final host = _RecordingHost(paths: _paths(root), startThrows: true);
      final c = TvBoxController(host: host);
      final didStart = await c.autostartIfEnabled(enabled: true);
      // 不抛即通过；返回 false 表示这次尝试没成功。
      expect(didStart, isFalse);
      expect(host.startCalls, 1);
    });
  });

  group('关闭自动启动联动停止', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('lcb_autostart_stop_');
    });

    tearDown(() {
      root.deleteSync(recursive: true);
    });

    test('开关关闭且环境运行中 → 停止', () async {
      final host = _RecordingHost(paths: _paths(root))..markRunning();
      final c = TvBoxController(host: host);
      final stopped = await c.stopIfRunningWhenAutostartOff(enabled: false);
      expect(stopped, isTrue);
      expect(host.stopCalls, 1);
    });

    test('开关打开 → 不停止', () async {
      final host = _RecordingHost(paths: _paths(root))..markRunning();
      final c = TvBoxController(host: host);
      final stopped = await c.stopIfRunningWhenAutostartOff(enabled: true);
      expect(stopped, isFalse);
      expect(host.stopCalls, 0);
    });

    test('开关关闭但环境未运行 → 不停止', () async {
      final host = _RecordingHost(paths: _paths(root));
      final c = TvBoxController(host: host);
      final stopped = await c.stopIfRunningWhenAutostartOff(enabled: false);
      expect(stopped, isFalse);
      expect(host.stopCalls, 0);
    });
  });
}
