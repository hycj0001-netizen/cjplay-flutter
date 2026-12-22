import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/script_runtime.dart';
import 'package:lai_cui_ba/services/source_host.dart';
import 'package:path/path.dart' as p;

/// Every runtime a config needs (`py`, `js`, `jar`) reaches `/proxy` through
/// the same listener. Creating a second one per runtime used to overwrite the
/// single `_server` slot: the first listener stayed bound with nothing holding
/// it, so it was never stopped and `port` fell back to 0 while a host was still
/// running. One listener per runtime is what the shared `_activeHost` routing
/// always implied.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('sr_listener_');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } on Object {
      // Temp dir; a leftover costs nothing.
    }
  });

  test('py/js/jar 共用一个监听端口，dispose 后端口真正释放', () async {
    final ports = <String, int>{};
    final runtime = ScriptRuntime(
      pythonPath: '',
      hostScript: '',
      cacheDir: Directory.systemTemp,
      // master 没有 androidJsHost 这一个开关：js 可跑由 node 三件套是否
      // 齐全表达（supportsJs）。这里给占位值即可——hostFactory 兜住每
      // 一种 kind，_buildHost 不会被调到，也就不会真起 node。
      nodePath: 'node',
      jsHostScript: 'js_site_host.js',
      jsDataDir: Directory.systemTemp.path,
      hostFactory: (kind) => _RecordingHost(kind, ports),
    );
    addTearDown(runtime.dispose);

    final jsFile = File(p.join(tmp.path, 'a.js'))
      ..writeAsStringSync('// js site');
    const source = SourceInfo(
      id: 's1',
      type: 'tvbox',
      name: 'x',
      url: '',
      spider: 'https://x/spider.jpg;md5;abc',
    );

    final js = await runtime.sourceFor(
      source: source,
      site: SiteInfo(key: 'k1', name: 'js 站', api: jsFile.path),
    );
    expect(js, isNotNull, reason: runtime.lastError);
    final jar = await runtime.sourceFor(
      source: source,
      site: const SiteInfo(key: 'k2', name: 'jar 站', api: 'csp_Demo'),
    );
    expect(jar, isNotNull, reason: runtime.lastError);

    expect(ports.keys, containsAll(<String>['js', 'jar']));
    // 第二个运行时必须挂在已有的监听上，而不是新开一个端口。
    expect(ports['jar'], ports['js']);
    expect(runtime.port, ports['js']);

    await runtime.dispose();
    // 只有一个监听，所以释放一次就该能重新绑定；残留的监听会让这里抛
    // SocketException（端口仍被占用）。
    final rebind = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      ports['js']!,
    );
    await rebind.close();
  });

  test('后一个运行时启动失败，不影响前一个的监听', () async {
    final runtime = ScriptRuntime(
      pythonPath: '',
      hostScript: '',
      cacheDir: Directory.systemTemp,
      // master 没有 androidJsHost 这一个开关：js 可跑由 node 三件套是否
      // 齐全表达（supportsJs）。这里给占位值即可——hostFactory 兜住每
      // 一种 kind，_buildHost 不会被调到，也就不会真起 node。
      nodePath: 'node',
      jsHostScript: 'js_site_host.js',
      jsDataDir: Directory.systemTemp.path,
      hostFactory: (kind) => _RecordingHost(kind, {}, failStart: kind == 'jar'),
    );
    addTearDown(runtime.dispose);

    final jsFile = File(p.join(tmp.path, 'a.js'))
      ..writeAsStringSync('// js site');
    const source = SourceInfo(
      id: 's1',
      type: 'tvbox',
      name: 'x',
      url: '',
      spider: 'https://x/spider.jpg;md5;abc',
    );
    final js = await runtime.sourceFor(
      source: source,
      site: SiteInfo(key: 'k1', name: 'js 站', api: jsFile.path),
    );
    expect(js, isNotNull, reason: runtime.lastError);
    final port = runtime.port;
    expect(port, isNot(0));

    final jar = await runtime.sourceFor(
      source: source,
      site: const SiteInfo(key: 'k2', name: 'jar 站', api: 'csp_Demo'),
    );
    expect(jar, isNull);
    expect(runtime.lastError, contains('jar host down'));
    // jar 的失败不该把 js 的代理端口一起关掉。
    expect(runtime.port, port);
    final stillUp = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 2),
    );
    await stillUp.close();
  });
}

/// Host that only records the port it was launched with.
class _RecordingHost extends SourceHost {
  _RecordingHost(this.kind, this.ports, {this.failStart = false})
    : super(executable: '', script: '', label: kind);

  final String kind;
  final Map<String, int> ports;
  final bool failStart;

  @override
  Future<void> start({int dartPort = 0}) async {
    if (failStart) throw const SourceHostException('jar host down');
    ports[kind] = dartPort;
  }

  @override
  Future<void> stop() async {}
}
