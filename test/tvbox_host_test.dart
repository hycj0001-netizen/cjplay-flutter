import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/tvbox_host.dart';
import 'package:lai_cui_ba/services/remote_jar_host.dart';
import 'package:path/path.dart' as p;

/// 测试专用路径：引擎与用户数据都落在同一个临时根下，便于统一清理，
/// 且绝不碰真实 APPDATA。
TvBoxPaths _testPaths(Directory root) => TvBoxPaths(
      rootOverride: Directory('${root.path}/engine'),
      dataRootOverride: Directory('${root.path}/data'),
      bundleRootOverride: Directory('${root.path}/bundle'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TvBoxPaths AVD 命名', () {
    test('模板名与实例名分开：TVBox_Host 模板 / LaiCuiBa_TVBox 实例', () {
      final paths = _testPaths(Directory.systemTemp.createTempSync('tvbox_name_'));
      addTearDown(() {
        if (paths.engineRoot.parent.existsSync()) {
          paths.engineRoot.parent.deleteSync(recursive: true);
        }
      });
      expect(paths.avdTemplateName, 'TVBox_Host');
      expect(paths.avdName, 'LaiCuiBa_TVBox');
      expect(paths.avdTemplateName, isNot(paths.avdName));
    });
  });

  group('TvBoxPaths 宿主 apk 位置', () {
    late Directory root;
    late TvBoxPaths paths;

    setUp(() {
      root = Directory.systemTemp.createTempSync('tvbox_apk_');
      paths = _testPaths(root);
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    // 用 p.join 拼，避免 Windows 反斜杠与测试里的 '/' 不一致。
    File bundled() => File(p.join(paths.bundleRoot.path, 'data', 'tvbox-host.apk'));
    File inPlugin() => File(p.join(paths.sdkDir, 'tvbox-host.apk'));

    test('宿主 apk 只认应用包 data/ 下的副本', () {
      // 原版的放法：apk 随 Windows 安装包发版更新，插件是「配一次就不动」
      // 的养老包，不带 apk。
      File(bundled().path).createSync(recursive: true);
      expect(paths.apkPath, bundled().path);
    });

    test('插件里残留的副本不再被采用', () {
      // 老插件（早期脚本打的）在 sdk/ 下留过一份，且是原版 com.langhuan.tv。
      // 回退过去会装上一个包名对不上的宿主，am start 永远起不来。
      File(inPlugin().path).createSync(recursive: true);
      File(bundled().path).createSync(recursive: true);
      expect(paths.apkPath, bundled().path);
      expect(paths.apkPath, isNot(contains('sdk')));
    });

    test('一个都没有时仍返回该路径，报错直接指向该放哪', () {
      expect(paths.apkPath, bundled().path);
    });
  });

  group('随包分发的宿主 apk', () {
    // 这条能拦住一次真实事故：把 BieCuiLe 安装目录里的原版 apk
    // （包名 com.langhuan.tv）当成我们的交付版打进安装包。装是装上了，
    // 但 `am start -n app.laicuiba.tv/.DesktopHostActivity` 找不到组件，
    // 环境「启动成功」却永远连不上，且报错指向不了根因。
    test('必须是改过包名的那份（app.laicuiba.tv），不是原版', () {
      final apk = File('assets/tvbox-host.apk');
      expect(apk.existsSync(), isTrue, reason: '宿主 apk 必须随仓库分发');

      final archive = ZipDecoder().decodeBytes(apk.readAsBytesSync());
      final manifest = archive.files.firstWhere(
        (file) => file.name == 'AndroidManifest.xml',
        orElse: () => throw StateError('apk 里没有 AndroidManifest.xml'),
      );
      // 二进制 XML 的字符串池可能是 UTF-8，也可能被 aapt2 重建成 UTF-16LE
      // （改包名重新签名后的那份就是后者），两种都解一遍再判。
      final bytes = manifest.content as List<int>;
      final text = '${utf8.decode(bytes, allowMalformed: true)}'
          '${String.fromCharCodes(<int>[
        for (var i = 0; i + 1 < bytes.length; i += 2)
          bytes[i] | (bytes[i + 1] << 8),
      ])}';
      expect(text, contains(TvBoxHost.hostPackageName));
      expect(
        text,
        isNot(contains('com.langhuan.tv')),
        reason: '这是原版包名，装进去 am start 不认识',
      );
    });
  });

  group('TvBoxStatus', () {
    test('初始态是未安装、非就绪、非忙碌', () {
      const s = TvBoxStatus();
      expect(s.phase, TvBoxPhase.notInstalled);
      expect(s.isReady, isFalse);
      expect(s.isBusy, isFalse);
    });

    test('starting/stopping 视作忙碌', () {
      expect(const TvBoxStatus(phase: TvBoxPhase.starting).isBusy, isTrue);
      expect(const TvBoxStatus(phase: TvBoxPhase.stopping).isBusy, isTrue);
      expect(const TvBoxStatus(phase: TvBoxPhase.running).isReady, isTrue);
      expect(const TvBoxStatus(phase: TvBoxPhase.failed).isReady, isFalse);
    });

    test('copyWith 可清空 message', () {
      const s = TvBoxStatus(phase: TvBoxPhase.failed, message: 'boom');
      final cleared = s.copyWith(clearMessage: true);
      expect(cleared.message, isNull);
      expect(cleared.phase, TvBoxPhase.failed);
    });
  });

  group('TvBoxManifest.fromJson', () {
    test('解析 list 形态的 files', () {
      final m = TvBoxManifest.fromJson(const {
        'version': '1.2.3',
        'files': [
          {'path': 'runtime/a.exe', 'bytes': 10, 'sha256': 'ABC'},
        ],
      });
      expect(m.version, '1.2.3');
      expect(m.files.single.path, 'runtime/a.exe');
      expect(m.files.single.bytes, 10);
      expect(m.files.single.sha256, 'abc'); // 转小写
    });

    test('兼容原版 map 形态 files', () {
      final m = TvBoxManifest.fromJson(const {
        'version': '1',
        'files': {
          'runtime/b.apk': {'bytes': 20, 'sha256': 'DEADBEEF'},
        },
      });
      expect(m.files.single.path, 'runtime/b.apk');
      expect(m.files.single.sha256, 'deadbeef');
    });
  });

  group('token', () {
    late Directory root;
    late TvBoxPaths paths;

    setUp(() {
      root = Directory.systemTemp.createTempSync('tvbox_token_');
      paths = _testPaths(root);
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('生成 64 位十六进制，同实例复用且不落盘', () {
      const fixed = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      final host = TvBoxHost(paths: paths, randomSource: () => fixed);
      expect(host.token(), fixed);
      // 同实例再取：必须还是同一个值，否则 `am start` 传下去的 token 与
      // jarHost 用的会不一致，宿主直接 403。
      expect(host.token(), fixed);
      // 不落盘：数据目录里不该出现任何带 token 的文件（token() 也不该顺手
      // 建出这个目录——建目录是安装/启动流程的事）。
      expect(File(paths.legacyTokenFile).existsSync(), isFalse);
      final dataRoot = Directory(paths.dataRoot.path);
      expect(dataRoot.existsSync(), isFalse, reason: 'token() 不该创建数据目录');
      final leftovers = dataRoot.existsSync()
          ? dataRoot
              .listSync(recursive: true)
              .whereType<File>()
              .map((f) => f.path)
              .where((path) => path.toLowerCase().contains('token'))
              .toList()
          : <String>[];
      expect(leftovers, isEmpty, reason: '宿主 token 只能存在于内存');
    });

    test('不同实例各自生成，不共享任何落盘状态', () {
      final a = TvBoxHost(paths: paths, randomSource: () => 'a' * 64);
      final b = TvBoxHost(paths: paths, randomSource: () => 'b' * 64);
      expect(a.token(), 'a' * 64);
      expect(b.token(), 'b' * 64);
      expect(a.token(), isNot(b.token()));
    });

    test('非法随机 token 抛异常', () {
      final host = TvBoxHost(paths: paths, randomSource: () => 'not-hex');
      expect(() => host.token(), throwsA(isA<TvBoxHostException>()));
    });

    test('旧版本遗留的明文 token 不会被读取', () {
      final legacy = 'c' * 64;
      File(paths.legacyTokenFile)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(legacy);
      final fresh = 'd' * 64;
      final host = TvBoxHost(paths: paths, randomSource: () => fresh);
      // 读盘恢复旧 token 就等于把凭证留在磁盘上，正是要取消的行为。
      expect(host.token(), fresh);
    });
  });

  group('hex', () {
    test('按半字节展开成小写十六进制', () {
      // 字母表如果错位（比如把 1 写成 9），token 依旧是 [a-f0-9]{64}，
      // 宿主照样接受，只有逐字节对照才看得出来，所以这里钉住顺序本身。
      expect(
        hex.encode(<int>[0x00, 0x01, 0x0a, 0x0f, 0x10, 0xff]),
        '00010a0f10ff',
      );
      expect(defaultRandomSource(), matches(RegExp(r'^[a-f0-9]{64}$')));
    });
  });

  group('probeInstalled', () {
    late Directory root;
    late TvBoxPaths paths;

    setUp(() {
      root = Directory.systemTemp.createTempSync('tvbox_probe_');
      paths = _testPaths(root);
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('关键部件缺失时为未安装', () {
      final host = TvBoxHost(paths: paths);
      final s = host.probeInstalled();
      expect(s.phase, TvBoxPhase.notInstalled);
    });

    test('关键部件齐全时为已安装并读取版本', () {
      _createFakeInstall(paths);
      File(paths.versionFile).writeAsStringSync('{"version":"9.9"}');
      final host = TvBoxHost(paths: paths);
      final s = host.probeInstalled();
      expect(s.phase, TvBoxPhase.installed);
      expect(s.version, '9.9');
    });
  });

  group('start 状态机', () {
    late Directory root;
    late TvBoxPaths paths;
    final stages = <String>[];
    final adbCalls = <List<String>>[];
    final launched = <String>[];
    final launchedArgs = <List<String>>[];

    setUp(() {
      root = Directory.systemTemp.createTempSync('tvbox_start_');
      paths = _testPaths(root);
      _createFakeInstall(paths);
      stages.clear();
      adbCalls.clear();
      launched.clear();
      launchedArgs.clear();
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    TvBoxHost makeHost({
      bool portOk = true,
      TvBoxPortProbe? portProbe,
      String bootValue = '1',
      bool Function(String)? adbThrow,
      List<TvBoxStatus>? statuses,
      List<String>? capturedLogs,
      bool hostPackagePresent = true,
      Future<void>? gate,
      bool emulatorAlreadyOnline = false,
      bool Function()? emulatorOnline,
    }) {
      return TvBoxHost(
        paths: paths,
        processStarter: (exe, args, {workingDirectory, environment}) async {
          launched.add(exe);
          launchedArgs.add(args);
          return _FakeProcess();
        },
        outputCapture: (process, logPath, label) async {
          capturedLogs?.add('$label|$logPath');
        },
        adbRunner: (args, {environment}) async {
          adbCalls.add(args);
          // 让第一次启动停在 boot 轮询里，好观察「启动还没结束」时的第二次点击。
          if (gate != null) await gate;
          if (adbThrow != null && adbThrow(args.join(' '))) {
            throw const TvBoxHostException('adb 模拟失败');
          }
          if (args.contains('getprop')) return Future.value(bootValue);
          // 重建 adb server 之后会轮询设备列表；不回话就会白等到超时。
          // 默认模拟「本机还没起 emulator」：只有已拉起或显式要求时才报在线，
          // 否则 start() 开头的复用探测会把所有常规启动都当成熟环境。
          if (args.contains('devices')) {
            final online = emulatorOnline != null
                ? emulatorOnline()
                : emulatorAlreadyOnline ||
                    launched.contains(paths.emulatorExe);
            return Future.value(
              online
                  ? 'List of devices attached\nemulator-5568\tdevice'
                  : 'List of devices attached',
            );
          }
          // pm path：模拟 guest 里宿主包在/不在。
          if (args.contains('pm') && args.contains('path')) {
            return hostPackagePresent
                ? 'package:/data/app/base.apk'
                : '';
          }
          return Future.value('ok');
        },
        portProbe: portProbe ?? (_) async => portOk,
        sleeper: (_) async {},
        randomSource: () => 'b' * 64,
        onStatus: statuses?.add,
        // ignore: prefer_initializing_formals
      );
    }

    test('start 只后台拉起宿主，不弹源配置窗口', () async {
      final statuses = <TvBoxStatus>[];
      final host = makeHost(statuses: statuses);
      await host.start(onStage: stages.add);

      expect(stages, contains('正在启动 Android 兼容环境…'));
      expect(stages, contains('正在等待环境就绪…'));
      expect(stages, contains('正在安装兼容宿主…'));
      expect(stages, contains('正在连接片源中转…'));
      // 只有 emulator 一个进程，不拉 scrcpy；开窗由 openConfigWindow 负责。
      expect(launched.length, 1);
      expect(launched.single, paths.emulatorExe);
      expect(stages, isNot(contains('正在打开源配置窗口…')));
      // adb 调用序列含 install / am start / forward。
      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('install -r'));
      expect(joined, contains('DesktopHostActivity'));
      expect(joined, contains('desktop_host_token'));
      expect(joined, contains('forward tcp:9978 tcp:9978'));
      // 最终态就绪。
      expect(host.status.phase, TvBoxPhase.running);
      expect(statuses.last.phase, TvBoxPhase.running);
    });

    test('启动还没结束时再点一次，不会起第二个 emulator', () async {
      final gate = Completer<void>();
      final host = makeHost(gate: gate.future);

      final first = host.start();
      final second = host.start();
      gate.complete();
      await Future.wait(<Future<void>>[first, second]);

      // 一个 AVD 只能有一个 emulator；第二个会被 AVD 锁顶掉，第一个则成了
      // 没人引用的孤儿进程。两次点击必须挂在同一次启动上。
      expect(launched.where((exe) => exe == paths.emulatorExe).length, 1);
      expect(identical(first, second), isTrue);
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('启动同步失败之后还能再启动一次', () async {
      // 未安装时 start 在第一个 await 之前就抛：清理动作必须排在赋值之后，
      // 否则失败的 future 会一直留在 _starting 里，装上插件也点不动了。
      root.deleteSync(recursive: true);
      final host = makeHost();
      await expectLater(host.start(), throwsA(isA<TvBoxHostException>()));

      _createFakeInstall(paths);
      await host.start();

      expect(host.status.phase, TvBoxPhase.running);
      expect(launched.where((exe) => exe == paths.emulatorExe).length, 1);
    });

    test('首次启动装宿主并写入 apk 指纹', () async {      final host = makeHost();
      await host.start(onStage: stages.add);

      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('install -r'));
      expect(stages, contains('正在安装兼容宿主…'));
      final stamp = File(paths.hostStampFile).readAsStringSync().trim();
      expect(stamp, isNotEmpty);
      expect(stamp, contains(':'));
    });

    test('apk 未变且 guest 有包时跳过重装宿主，仍 am start + forward', () async {
      final first = makeHost();
      await first.start();

      adbCalls.clear();
      stages.clear();
      final second = makeHost();
      await second.start(onStage: stages.add);

      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      // 不重装、不弹安装阶段。
      expect(joined, isNot(contains('install -r')));
      expect(stages, isNot(contains('正在安装兼容宿主…')));
      // 但宿主进程和端口转发每次都要重建（stop 把它们清了）。
      expect(joined, contains('DesktopHostActivity'));
      expect(joined, contains('forward tcp:9978 tcp:9978'));
      expect(second.status.phase, TvBoxPhase.running);
    });

    test('本地指纹在但 guest 包被清掉时仍重装（避开原版的坑）', () async {
      final first = makeHost();
      await first.start();

      adbCalls.clear();
      final second = makeHost(hostPackagePresent: false);
      await second.start();

      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('install -r'));
    });

    test('apk 指纹变化（客户端升级换了包）时重装宿主', () async {
      final first = makeHost();
      await first.start();

      adbCalls.clear();
      // 模拟客户端升级：它带来的 data/tvbox-host.apk 内容与 mtime 都变了。
      final apk = File(paths.apkPath);
      apk.writeAsStringSync('new-apk-content');
      apk.setLastModifiedSync(
        DateTime.now().add(const Duration(seconds: 10)),
      );

      final second = makeHost();
      await second.start();

      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('install -r'));
    });

    test('客户端缺宿主 apk 时立刻报出它该在哪，不白等一次 boot', () async {
      // apk 属于客户端安装包，不在插件里。缺失时如果等到 boot 之后再
      // adb install，用户要白等几分钟才看到一句 `failed to stat`。
      File(paths.apkPath).deleteSync();
      final host = makeHost();
      Object? caught;
      try {
        await host.start();
      } on Object catch (e) {
        caught = e;
      }

      expect(caught, isA<TvBoxHostException>());
      expect('$caught', contains('tvbox-host.apk'));
      expect('$caught', contains('重装客户端'));
      expect(host.status.phase, TvBoxPhase.failed);
      expect(launched, isEmpty, reason: 'apk 都没有就不要起 emulator');
    });

    test('启动时接管 emulator 输出到数据目录日志（drain 管道防卡死）', () async {
      final captured = <String>[];
      final host = makeHost(capturedLogs: captured);
      await host.start();

      // 只有 emulator 走输出捕获，scrcpy 不必；路径必须是数据目录的 emulator.log。
      expect(captured.length, 1);
      expect(captured.single, 'emulator|${paths.emulatorLogFile}');
    });

    test('jarHost() 注入自愈：403 时重递当前内存 token', () async {
      // token 不落盘后，客户端重启会拿到新 token 而宿主持有旧的，所有 RPC 都
      // 403。own 档必须能自己把 token 再递一遍，而不是逼用户重启整个环境。
      final host = makeHost();
      final jar = host.jarHost() as RemoteJarHost;
      expect(jar.token, host.token());
      expect(jar.reAuthorize, isNotNull, reason: 'own 档必须能自愈 stale token');

      adbCalls.clear();
      final fresh = await jar.reAuthorize!();

      expect(fresh, host.token());
      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('am start'));
      expect(joined, contains('desktop_host_token ${host.token()}'));
    });

    test('运行中重开配置窗口只拉 scrcpy，不重走启动链路、不弹阶段', () async {
      final host = makeHost();
      await host.start(onStage: stages.add);
      // start 后只有 emulator；窗口要手动点「打开源配置窗口」才起。
      expect(launched.length, 1);
      final adbAfterStart = adbCalls.length;
      final stagesAfterStart = stages.length;

      await host.openConfigWindow();

      // 只多起一个 scrcpy 进程，且不是 emulator。
      expect(launched.length, 2);
      expect(launched.last, paths.scrcpyExe);
      // 没有任何新的 adb 调用（不重装宿主、不 am start、不 forward、不探活）。
      expect(adbCalls.length, adbAfterStart);
      // 没有新的阶段通知。
      expect(stages.length, stagesAfterStart);
      // 状态保持运行中，不回退。
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('未运行时重开配置窗口抛异常', () async {
      final host = makeHost();
      expect(
        () => host.openConfigWindow(),
        throwsA(isA<TvBoxHostException>()),
      );
    });

    test('emulator 参数包含 swiftshader、5568、-no-window', () async {
      final host = makeHost();
      await host.start();
      final emuArgs = launchedArgs.first;
      expect(emuArgs, contains('-no-window'));
      expect(emuArgs, contains('swiftshader_indirect'));
      expect(emuArgs, contains('5568'));
      expect(emuArgs, contains('-avd'));
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('启动时擦掉旧版本遗留的明文 token', () async {
      // 升级上来的用户数据目录里还躺着历史 token；它已经无用，但仍是能调
      // 宿主任意 spider 的 bearer 凭证，必须在启动时清掉。
      File(paths.legacyTokenFile)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('e' * 64);

      final host = makeHost();
      await host.start();

      expect(File(paths.legacyTokenFile).existsSync(), isFalse);
    });

    test('启动后把 adbd 提权到 root（jar 投递需要 chown/chmod/读 uid）', () async {
      final host = makeHost();
      await host.start();

      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('root'));
      // root 必须在装宿主 apk 之前发出，这样 JarStager 全程都在 root 下跑。
      final rootIdx = adbCalls.indexWhere((c) => c.length == 1 && c.first == 'root');
      final installIdx = adbCalls.indexWhere((c) => c.contains('install'));
      expect(rootIdx, isNot(-1));
      expect(installIdx, isNot(-1));
      expect(rootIdx, lessThan(installIdx));
    });

    test('已有在线 emulator 时直接复用：不起第二个，也不清它在用的 AVD 锁', () async {
      final avd = Directory('${paths.avdDir}/${paths.avdName}.avd')
        ..createSync(recursive: true);
      final lock = File('${avd.path}/multiinstance.lock')
        ..writeAsStringSync('held-by-running-emulator');

      final host = makeHost(emulatorAlreadyOnline: true);
      await host.start(onStage: stages.add);

      expect(launched, isEmpty, reason: '在线实例必须复用，不能再起一个抢 AVD');
      expect(lock.existsSync(), isTrue, reason: '在线实例持有的锁不能被当成残留清掉');
      final joined = adbCalls.map((c) => c.join(' ')).join('\n');
      expect(joined, contains('DesktopHostActivity'));
      expect(joined, contains('forward tcp:9978 tcp:9978'));
      expect(joined, contains('forward tcp:10079 tcp:10079'));
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('启动宿主前先 force-stop，清掉上一会话残留的爬虫缓存', () async {
      final host = makeHost();
      await host.start();

      final flat = adbCalls.map((c) => c.join(' ')).toList();
      final stopIdx = flat.indexWhere(
        (c) => c == 'shell am force-stop ${TvBoxHost.hostPackageName}',
      );
      final startIdx = flat.indexWhere((c) => c.contains('DesktopHostActivity'));
      expect(stopIdx, isNot(-1), reason: '必须先结束旧宿主进程');
      expect(startIdx, isNot(-1));
      expect(stopIdx, lessThan(startIdx), reason: 'force-stop 要在带 token 启动之前');
    });

    test('源配置窗口标题锁定为 LaiCuiBa TVBox - Source configuration', () async {
      final host = makeHost();
      await host.start();
      await host.openConfigWindow();
      // 开窗后最后一个进程是 scrcpy，标题作为独立参数传入。
      final scrcpyArgs = launchedArgs.last;
      expect(scrcpyArgs, contains('--window-title'));
      final idx = scrcpyArgs.indexOf('--window-title');
      expect(scrcpyArgs[idx + 1], 'LaiCuiBa TVBox - Source configuration');
      // 固定为设备宽度的一半，避免窗口按屏幕高度自动铺满。
      expect(scrcpyArgs, contains('--window-width=960'));
    });

    test('运行中进入设置页刷新，状态不被探测冲回已安装', () async {
      final host = makeHost();
      await host.start();
      expect(host.status.phase, TvBoxPhase.running);
      // 进入设置页会调 probeInstalled；启动态必须优先保留。
      final probed = host.probeInstalled();
      expect(probed.phase, TvBoxPhase.running);
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('boot 超时置 failed 并抛异常', () async {
      final host = makeHost(
        bootValue: '',
        adbThrow: (cmd) => cmd.contains('getprop'),
      );
      Object? caught;
      try {
        await host.start(bootTimeout: const Duration(milliseconds: 1));
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<TvBoxHostException>());
      expect(host.status.phase, TvBoxPhase.failed);
      // 失败后进设置页刷新，仍应保留 failed，不能回落成已安装。
      expect(host.probeInstalled().phase, TvBoxPhase.failed);
    });

    test('建 forward 之前先撤掉本 server 上残留的同名规则', () async {
      // 客户端被升级强杀时 adb server 还活着，它手上的 forward 规则会指到一
      // 个已经不存在的 guest 端口：不先撤掉，forward 照样"成功"，要到探活
      // 阶段才炸，报错指向不了根因。
      final host = makeHost();
      await host.start();

      final flat = adbCalls.map((c) => c.join(' ')).toList();
      final removeIdx = flat.indexOf('forward --remove tcp:9978');
      final forwardIdx = flat.indexOf('forward tcp:9978 tcp:9978');
      expect(removeIdx, isNot(-1), reason: '启动时必须先清残留规则');
      expect(forwardIdx, isNot(-1));
      expect(removeIdx, lessThan(forwardIdx));
      expect(flat, contains('forward --remove tcp:10079'));
    });

    test('端口被占用时重建 adb server 再试一次，能自己起来', () async {
      // 真实报错是 `cannot bind to 127.0.0.1:9978 (10048)`：上一次的 adb
      // server 还握着那个本机监听。重建 server 就把监听放掉了。
      var failuresLeft = 1;
      final host = makeHost(
        adbThrow: (cmd) {
          if (!cmd.contains('forward tcp:') || cmd.contains('--remove')) {
            return false;
          }
          if (failuresLeft == 0) return false;
          failuresLeft--;
          return true;
        },
      );
      await host.start();

      final flat = adbCalls.map((c) => c.join(' ')).toList();
      expect(flat, contains('kill-server'));
      expect(flat, contains('start-server'));
      // 重建之后重新建过 forward，最终就绪。
      expect(
        flat.where((c) => c == 'forward tcp:9978 tcp:9978').length,
        2,
        reason: '失败一次、重建 server 后重试一次',
      );
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('两次都建不起来时报端口转发失败，而不是一句 adb 报错', () async {
      final host = makeHost(
        adbThrow: (cmd) =>
            cmd.contains('forward tcp:') && !cmd.contains('--remove'),
      );
      Object? caught;
      try {
        await host.start();
      } on Object catch (e) {
        caught = e;
      }

      expect(caught, isA<TvBoxHostException>());
      expect('$caught', contains('端口转发失败'));
      expect('$caught', contains('9978'));
      expect('$caught', contains('10079'));
      // 用户能照着做：关掉占端口的程序 / 等连接释放。
      expect('$caught', contains('关掉'));
      expect(host.status.phase, TvBoxPhase.failed);
    });

    test('9978 探活失败置 failed', () async {
      final host = makeHost(portOk: false);
      Object? caught;
      try {
        await host.start(portTimeout: const Duration(milliseconds: 1));
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<TvBoxHostException>());
      expect(host.status.phase, TvBoxPhase.failed);
    });

    test('复用旧模拟器探活失败时，自动收掉它再冷启动重试一次', () async {
      // 在线升级/强杀后留下的旧模拟器可能在跑，但 guest 里的宿主进程起不来：
      // boot、install、am start、forward 都成功，只有 9978 永远不监听。
      // 若不重启它，每次重试都会复用同一台，表现为「升级后再也起不来」。
      var emulatorKilled = false;
      var coldStarts = 0;
      final host = TvBoxHost(
        paths: paths,
        processStarter: (exe, args, {workingDirectory, environment}) async {
          launched.add(exe);
          launchedArgs.add(args);
          if (exe == paths.emulatorExe) coldStarts++;
          return _FakeProcess();
        },
        outputCapture: (process, logPath, label) async {},
        adbRunner: (args, {environment}) async {
          adbCalls.add(args);
          if (args.contains('getprop')) return '1';
          if (args.contains('devices')) {
            final online = !emulatorKilled || coldStarts > 0;
            return online
                ? 'List of devices attached\nemulator-5568\tdevice'
                : 'List of devices attached';
          }
          if (args.contains('emu') && args.contains('kill')) {
            emulatorKilled = true;
            return 'OK';
          }
          if (args.contains('pm') && args.contains('path')) {
            return 'package:/data/app/base.apk';
          }
          return 'ok';
        },
        // 旧实例在时端口永远不通；冷启动出了新实例才通。
        portProbe: (port) async => coldStarts > 0,
        sleeper: (_) async {},
        randomSource: () => 'b' * 64,
        // ignore: prefer_initializing_formals
      );

      await host.start(portTimeout: const Duration(milliseconds: 1));

      expect(host.status.phase, TvBoxPhase.running);
      expect(emulatorKilled, isTrue, reason: '必须先收掉旧模拟器');
      expect(coldStarts, 1, reason: '旧实例收掉后应重新拉起一台 emulator');
      final flat = adbCalls.map((c) => c.join(' ')).toList();
      expect(flat, contains('emu kill'));
      expect(
        flat.where((c) => c.contains('DesktopHostActivity')).length,
        2,
        reason: '旧实例一次失败后，冷启动再走一遍宿主启动',
      );
      // 冷启动的 forward 必须重新建：旧规则指向已被收掉的 guest 端口。
      expect(
        flat.where((c) => c == 'forward tcp:9978 tcp:9978').length,
        greaterThanOrEqualTo(2),
      );
    });

    test('复用的还是坏实例时只重试一次，最终仍置 failed', () async {
      var emulatorKilled = false;
      var coldStarts = 0;
      final host = TvBoxHost(
        paths: paths,
        processStarter: (exe, args, {workingDirectory, environment}) async {
          launched.add(exe);
          if (exe == paths.emulatorExe) coldStarts++;
          return _FakeProcess();
        },
        outputCapture: (process, logPath, label) async {},
        adbRunner: (args, {environment}) async {
          adbCalls.add(args);
          if (args.contains('getprop')) return '1';
          if (args.contains('devices')) {
            final online = !emulatorKilled || coldStarts > 0;
            return online
                ? 'List of devices attached\nemulator-5568\tdevice'
                : 'List of devices attached';
          }
          if (args.contains('emu') && args.contains('kill')) {
            emulatorKilled = true;
            return 'OK';
          }
          if (args.contains('pm') && args.contains('path')) {
            return 'package:/data/app/base.apk';
          }
          return 'ok';
        },
        portProbe: (port) async => false,
        sleeper: (_) async {},
        randomSource: () => 'b' * 64,
        // ignore: prefer_initializing_formals
      );

      Object? caught;
      try {
        await host.start(portTimeout: const Duration(milliseconds: 1));
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<TvBoxHostException>());
      expect('$caught', contains('9978'));
      expect(host.status.phase, TvBoxPhase.failed);
      // 一次复用失败 + 一次冷启动失败后必须停下，不能无限重试。
      expect(coldStarts, 1);
      expect(
        adbCalls.where((c) => c.contains('emu') && c.contains('kill')).length,
        1,
      );
    });

    test('9978 通了但 10079 还没起，同样不算就绪', () async {
      // 就绪判定必须覆盖 jar 中转口：宿主冷启动时 RPC 监听比播放代理晚几秒
      // bind，先放行就会让 jar 源拿到「连不上兼容宿主」，而那种失败是按页
      // 缓存的，用户看到的是「所有网盘源都加载不出来」且不会自愈。
      final probed = <int>[];
      final host = makeHost(
        portProbe: (port) async {
          probed.add(port);
          return port == 9978;
        },
      );
      Object? caught;
      try {
        await host.start(portTimeout: const Duration(milliseconds: 1));
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<TvBoxHostException>());
      expect('$caught', contains('10079'));
      expect(probed, containsAll(<int>[9978, 10079]));
      expect(host.status.phase, TvBoxPhase.failed);
    });

    test('两个端口都通时才落 running', () async {
      final probed = <int>[];
      final host = makeHost(
        portProbe: (port) async {
          probed.add(port);
          return true;
        },
      );
      await host.start();
      expect(probed, containsAll(<int>[9978, 10079]));
      expect(host.status.phase, TvBoxPhase.running);
    });

    test('未安装时 start 直接抛异常', () async {
      final emptyRoot = Directory.systemTemp.createTempSync('tvbox_empty_');
      addTearDown(() {
        if (emptyRoot.existsSync()) emptyRoot.deleteSync(recursive: true);
      });
      final host = TvBoxHost(paths: _testPaths(emptyRoot));
      expect(() => host.start(), throwsA(isA<TvBoxHostException>()));
      expect(host.status.phase, TvBoxPhase.notInstalled);
    });
  });

  group('手动替换模板目录名', () {
    test('清单仍是旧模板名、ZIP 里换成 TVBox_Host.avd，安装照常成功', () async {
      // 用户直接把 ZIP 里的模板目录改名，不重新生成清单。installFromZip
      // 的校验是「遍历 ZIP entry 去清单找期望值」，改名的 entry 找不到就
      // 跳过校验，所以不该报错，且新模板被复制到 LaiCuiBa_TVBox 实例。
      final root = Directory.systemTemp.createTempSync('tvbox_rename_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      final config = utf8.encode('target=android-34\n');
      final archive = Archive();
      // ZIP 里是 TVBox_Host.avd（用户改过名）。
      const zipPath = 'avd-template/TVBox_Host.avd/config.ini';
      archive.addFile(ArchiveFile(zipPath, config.length, config));
      // 插件骨架：不含宿主 apk（它随客户端安装包走）。
      for (final f in <String>[
        'sdk/emulator/emulator.exe',
        'sdk/platform-tools/adb.exe',
      ]) {
        final b = utf8.encode('x');
        archive.addFile(ArchiveFile(f, b.length, b));
      }
      // 清单里故意写旧的 LcbHost.avd 路径，且 hash 也不对应——模拟没重打包。
      final manifest = utf8.encode(jsonEncode({
        'version': '1.0',
        'files': [
          {
            'path': 'avd-template/LcbHost.avd/config.ini',
            'bytes': config.length,
            'sha256': sha256.convert(config).toString(),
          },
        ],
      }));
      archive.addFile(ArchiveFile('tvbox-runtime.json', manifest.length, manifest));
      final zip = '${root.path}/renamed.zip';
      File(zip).writeAsBytesSync(ZipEncoder().encode(archive));

      final host = TvBoxHost(paths: paths, randomSource: () => 'a' * 64);
      final result = await host.installFromZip(zip);
      expect(result.version, '1.0');
      expect(paths.isInstalled, isTrue);
      // 新实例（LaiCuiBa_TVBox.avd）由 TVBox_Host.avd 模板复制而来。
      expect(
        File('${paths.avdDir}/${paths.avdName}.avd/config.ini').existsSync(),
        isTrue,
      );
    });
  });

  group('清单与包内容不一致', () {
    test('清单登记了包内没带的文件（老插件不带 apk）仍能装', () async {
      // 已交付的那份 1.66GB 插件是旧脚本打的：清单里有 sdk/tvbox-host.apk
      // （而且是原版 com.langhuan.tv），包里并没有这个文件。校验是「遍历
      // ZIP entry 去清单找期望值」，清单多出来的条目不会被检查——这条容忍
      // 正是那份包至今还能装的原因。若改成严格比对，用户手上的包全废。
      final root = Directory.systemTemp.createTempSync('tvbox_manifest_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);

      final files = <String, List<int>>{
        'sdk/emulator/emulator.exe': utf8.encode('emu'),
        'sdk/platform-tools/adb.exe': utf8.encode('adb'),
        'avd-template/TVBox_Host.avd/config.ini':
            utf8.encode('target=android-34\n'),
      };
      final archive = Archive();
      final records = <Map<String, Object>>[];
      files.forEach((path, bytes) {
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
        records.add({
          'path': path,
          'bytes': bytes.length,
          'sha256': sha256.convert(bytes).toString(),
        });
      });
      // 清单多登记一个包里没有的宿主 apk。
      records.add({
        'path': 'sdk/tvbox-host.apk',
        'bytes': 17654712,
        'sha256': '6' * 64,
      });
      final manifest = utf8.encode(jsonEncode({
        'version': '1.0',
        'files': records,
      }));
      archive.addFile(ArchiveFile('tvbox-runtime.json', manifest.length, manifest));
      final zip = '${root.path}/legacy.zip';
      File(zip).writeAsBytesSync(ZipEncoder().encode(archive));

      final host = TvBoxHost(paths: paths, randomSource: () => 'a' * 64);
      await host.installFromZip(zip);

      expect(paths.isInstalled, isTrue);
      // 包里没带，引擎里自然也没有——宿主 apk 从客户端取。
      expect(File(p.join(paths.sdkDir, 'tvbox-host.apk')).existsSync(), isFalse);
    });
  });

  group('取消安装', () {
    test('取消由 worker 自己收尾：关句柄、删暂存，引擎不落成', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_cancel_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);

      // 文件多到能发几次进度；取消点固定在第一条进度之后。
      final archive = Archive();
      final records = <Map<String, Object>>[];
      for (var i = 0; i < 120; i++) {
        final bytes = utf8.encode('chunk-$i');
        archive.addFile(ArchiveFile('sdk/data/f$i.bin', bytes.length, bytes));
        records.add({
          'path': 'sdk/data/f$i.bin',
          'bytes': bytes.length,
          'sha256': sha256.convert(bytes).toString(),
        });
      }
      final manifest =
          utf8.encode(jsonEncode({'version': '1.0', 'files': records}));
      archive.addFile(ArchiveFile('tvbox-runtime.json', manifest.length, manifest));
      final zip = '${root.path}/plugin.zip';
      File(zip).writeAsBytesSync(ZipEncoder().encode(archive));

      var cancel = false;
      final host = TvBoxHost(paths: paths, randomSource: () => 'a' * 64);
      await expectLater(
        host.installFromZip(
          zip,
          onProgress: (done, total) {
            if (done >= 8) cancel = true;
          },
          isCancelled: () => cancel,
        ),
        throwsA(isA<TvBoxInstallCancelled>()),
      );

      // 暂存不留半安装产物，引擎也没被换掉。
      expect(Directory(paths.stagingDir).existsSync(), isFalse);
      expect(paths.engineRoot.existsSync(), isFalse);
      expect(paths.isInstalled, isFalse);
      // 最关键的一条：ZIP 句柄已由 worker 关闭。Windows 上未关闭的文件
      // 删不掉，取消后用户重选同一个包会直接失败——这正是老实现
      // （Isolate.immediate 直接杀）留下的坑。
      expect(() => File(zip).deleteSync(), returnsNormally);
    });
  });

  group('插件升级 / 用户数据保留', () {
    /// 造一个最小合法插件 ZIP：清单 tvbox-runtime.json + 引擎骨架 + AVD 模板。
    /// 每个文件 hash 都算准，能走完 installFromZip 的校验链路。
    String makePluginZip(Directory root, String name, String version) {
      final files = <String, List<int>>{
        'sdk/emulator/emulator.exe': utf8.encode('emu-$version'),
        'sdk/platform-tools/adb.exe': utf8.encode('adb-$version'),
        'sdk/platforms/.keep': const <int>[],
        'avd-template/TVBox_Host.avd/config.ini': utf8.encode('target=android-34\n'),
        'avd-template/TVBox_Host.avd/userdata-qemu.img': utf8.encode('base-$version'),
      };
      final archive = Archive();
      final records = <Map<String, Object>>[];
      files.forEach((path, bytes) {
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
        records.add({
          'path': path,
          'bytes': bytes.length,
          'sha256': sha256.convert(bytes).toString(),
        });
      });
      final manifest = utf8.encode(jsonEncode({
        'version': version,
        'files': records,
      }));
      archive.addFile(ArchiveFile('tvbox-runtime.json', manifest.length, manifest));
      final zipPath = '${root.path}/$name.zip';
      File(zipPath).writeAsBytesSync(ZipEncoder().encode(archive));
      return zipPath;
    }

    test('升级插件只换引擎，AVD 用户数据与 token 原地保留', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_upgrade_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);

      // 宿主 apk 属于客户端安装包，不在插件里：安装和升级都必须原样不碰。
      final bundledApk = File(paths.apkPath)
        ..createSync(recursive: true)
        ..writeAsStringSync('client-apk');

      // 首次安装：AVD 应从 avd-template 复制到用户数据目录。
      final v1 = makePluginZip(root, 'plugin-v1', '1.0');
      final host1 = TvBoxHost(paths: paths, randomSource: () => 'a' * 64);
      await host1.installFromZip(v1);
      expect(host1.status.phase, TvBoxPhase.installed);
      expect(paths.isInstalled, isTrue);

      final avdIni = File('${paths.avdDir}/${paths.avdName}.ini');
      expect(avdIni.existsSync(), isTrue);
      expect(avdIni.readAsStringSync(), contains(paths.avdDir));
      expect(
        File('${paths.avdDir}/${paths.avdName}.avd/config.ini').readAsStringSync(),
        'target=android-34\n',
      );

      // 模拟用户数据：源配置/登录态存在 AVD 的 qcow2 与一个额外文件里。
      final userdata = File('${paths.avdDir}/${paths.avdName}.avd/userdata-qemu.img.qcow2');
      userdata.writeAsStringSync('source-config-and-login');
      final sourceDb = File('${paths.avdDir}/${paths.avdName}.avd/source_settings.db');
      sourceDb.writeAsStringSync('my sources');

      // 升级到 v2：引擎内容变了（emu-2.0），AVD 模板内容也变了。
      final v2 = makePluginZip(root, 'plugin-v2', '2.0');
      final host2 = TvBoxHost(paths: paths, randomSource: () => 'f' * 64);
      await host2.installFromZip(v2);

      // 引擎已换。
      expect(File(paths.versionFile).readAsStringSync(), contains('2.0'));
      expect(File(paths.emulatorExe).readAsStringSync(), 'emu-2.0');
      // 客户端的宿主 apk 一个字节都没动。
      expect(bundledApk.readAsStringSync(), 'client-apk');
      // 用户数据一个字节都没动。
      expect(userdata.readAsStringSync(), 'source-config-and-login');
      expect(sourceDb.readAsStringSync(), 'my sources');
      expect(
        File('${paths.avdDir}/${paths.avdName}.avd/config.ini').readAsStringSync(),
        'target=android-34\n',
        reason: 'AVD config 不能被升级包的模板覆盖',
      );
    });

    test('卸载只删引擎，用户数据仍在', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_uninstall_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      final zip = makePluginZip(root, 'plugin', '1.0');
      final host = TvBoxHost(paths: paths, randomSource: () => 'a' * 64);
      await host.installFromZip(zip);

      final userdata = File('${paths.avdDir}/${paths.avdName}.avd/userdata-qemu.img.qcow2');
      userdata.writeAsStringSync('keep-me');
      host.uninstall();

      expect(paths.engineRoot.existsSync(), isFalse);
      expect(userdata.readAsStringSync(), 'keep-me');
      expect(host.status.phase, TvBoxPhase.notInstalled);
    });
  });

  group('stop', () {
    test('停止后回到已安装态', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_stop_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      _createFakeInstall(paths);
      final host = TvBoxHost(
        paths: paths,
        adbRunner: (args, {environment}) async => 'ok',
      );
      await host.stop();
      expect(host.status.phase, TvBoxPhase.installed);
    });

    test('停止时按 emulator pid 杀整棵进程树（含 qemu 子进程）', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_stop_tree_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      _createFakeInstall(paths);
      const emulatorPid = 4321;
      final killed = <int>[];
      final host = TvBoxHost(
        paths: paths,
        processStarter: (exe, args, {workingDirectory, environment}) async =>
            _FakeProcess(fakePid: emulatorPid),
        outputCapture: (process, logPath, label) async {},
        processTreeKiller: (pid) async {
          killed.add(pid);
        },
        adbRunner: (args, {environment}) async {
          if (args.contains('getprop')) return '1';
          return 'ok';
        },
        portProbe: (_) async => true,
        sleeper: (_) async {},
        randomSource: () => 'c' * 64,
      );
      await host.start();
      expect(host.status.phase, TvBoxPhase.running);

      await host.stop();
      expect(killed, <int>[emulatorPid],
          reason: '必须杀 emulator 整棵进程树，不能只 kill 父进程留孤儿 qemu');
      expect(host.status.phase, TvBoxPhase.installed);
    });

    test('停止复用来的 emulator 时通过模拟器控制台清掉遗留实例', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_stop_reused_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      _createFakeInstall(paths);
      final adbCalls = <List<String>>[];
      final launched = <String>[];
      final host = TvBoxHost(
        paths: paths,
        processStarter: (exe, args, {workingDirectory, environment}) async {
          launched.add(exe);
          return _FakeProcess();
        },
        outputCapture: (process, logPath, label) async {},
        adbRunner: (args, {environment}) async {
          adbCalls.add(args);
          if (args.contains('devices')) {
            return 'List of devices attached\nemulator-5568\tdevice';
          }
          if (args.contains('getprop')) return '1';
          return 'ok';
        },
        portProbe: (_) async => true,
        sleeper: (_) async {},
        randomSource: () => 'd' * 64,
      );
      await host.start();
      expect(launched, isEmpty, reason: '已有在线 emulator，应复用而不是再起一个');

      adbCalls.clear();
      await host.stop();

      final flat = adbCalls.map((c) => c.join(' ')).toList();
      expect(flat, contains('emu kill'),
          reason: '复用时本实例没有进程句柄，只能通过模拟器控制台结束遗留 qemu');
      expect(host.status.phase, TvBoxPhase.installed);
    });

    test('未启动时 stop 不调用进程树 killer', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_stop_nokill_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      _createFakeInstall(paths);
      final killed = <int>[];
      final host = TvBoxHost(
        paths: paths,
        processTreeKiller: (pid) async {
          killed.add(pid);
        },
        adbRunner: (args, {environment}) async => 'ok',
      );
      await host.stop();
      expect(killed, isEmpty);
    });
  });

  group('后台 isolate 安装', () {
    /// 造一个含 20MB 不可压缩数据的插件 ZIP：deflate 压不动，解压 + SHA256
    /// 需要数百毫秒，才足以观察 UI isolate 是否被占住。
    String makeHeavyZip(Directory root, {bool corruptHash = false}) {
      final rnd = Random(7);
      final blob = Uint8List(20 * 1024 * 1024);
      for (var i = 0; i < blob.length; i++) {
        blob[i] = rnd.nextInt(256);
      }
      final files = <String, List<int>>{
        'sdk/emulator/emulator.exe': utf8.encode('emu'),
        'sdk/platform-tools/adb.exe': utf8.encode('adb'),
        'sdk/system-images/android-34/system.img': blob,
        'avd-template/TVBox_Host.avd/config.ini':
            utf8.encode('target=android-34\n'),
      };
      final archive = Archive();
      final records = <Map<String, Object>>[];
      files.forEach((path, bytes) {
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
        records.add({
          'path': path,
          'bytes': bytes.length,
          // 反证用：故意写错一个 hash，安装必须在落成前中止。
          'sha256': corruptHash && path.contains('system.img')
              ? '0'.padRight(64, '0')
              : sha256.convert(bytes).toString(),
        });
      });
      final manifest = utf8.encode(jsonEncode({
        'version': '1.0',
        'files': records,
      }));
      archive.addFile(
        ArchiveFile('tvbox-runtime.json', manifest.length, manifest),
      );
      final zipPath = '${root.path}/plugin-${corruptHash ? 'bad' : 'ok'}.zip';
      File(zipPath).writeAsBytesSync(ZipEncoder().encode(archive));
      return zipPath;
    }

    test('进度与阶段回调穿透 isolate，解压期间 UI 线程仍可调度', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_isolate_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      final zipPath = makeHeavyZip(root);

      // 5ms 一跳的定时器只在 UI isolate 的事件循环里跑：若解压阻塞主线程，
      // 解压结束前它一跳都不会执行。
      var ticks = 0;
      final timer = Timer.periodic(const Duration(milliseconds: 5), (_) => ticks++);
      final progress = <int>[];
      var stage = '';
      final watch = Stopwatch()..start();
      TvBoxManifest? installed;
      try {
        installed = await TvBoxHost(paths: paths).installFromZip(
          zipPath,
          onProgress: (done, total) => progress.add(done),
          onStage: (s) => stage = s,
        );
      } finally {
        timer.cancel();
        watch.stop();
      }

      expect(installed.version, '1.0');
      // 进度来自后台 isolate：末项等于解压条目总数（4 个文件 + 清单自身）。
      expect(progress, isNotEmpty);
      expect(progress.last, 5);
      // 首次安装要复制 AVD 模板，阶段文案必须透传出来。
      expect(stage, contains('环境模板'));
      expect(paths.isInstalled, isTrue);
      // 仅在解压确实耗掉可观时间时断言；瞬间完成的机器上跳过，避免误报。
      if (watch.elapsedMilliseconds > 120) {
        expect(ticks, greaterThan(2), reason: 'UI isolate 不应被解压阻塞');
      }
    });

    test('清单哈希不符时报错、暂存清理干净、引擎不落成', () async {
      final root = Directory.systemTemp.createTempSync('tvbox_badhash_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final paths = _testPaths(root);
      final zipPath = makeHeavyZip(root, corruptHash: true);

      await expectLater(
        TvBoxHost(paths: paths).installFromZip(zipPath),
        throwsA(isA<TvBoxHostException>()),
      );
      expect(paths.isInstalled, isFalse, reason: '校验失败不应留下半个引擎');
      expect(Directory(paths.stagingDir).existsSync(), isFalse);
    });
  });
}

/// 造一个「已安装」的假目录：可执行文件存在即可，内容不重要（编排被 mock）。
void _createFakeInstall(TvBoxPaths paths) {
  File(paths.emulatorExe).createSync(recursive: true);
  File(paths.adbExe).createSync(recursive: true);
  File(paths.apkPath).createSync(recursive: true);
  // isInstalled 现在要求真正的 AVD 目录在用户数据侧就位。
  Directory('${paths.avdDir}/${paths.avdName}.avd').createSync(recursive: true);
}

class _FakeProcess implements Process {
  @override
  Future<int> get exitCode => Completer<int>().future;

  @override
  IOSink get stdin => throw UnimplementedError();

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;

  _FakeProcess({this.fakePid = 1});

  final int fakePid;

  @override
  int get pid => fakePid;
}
