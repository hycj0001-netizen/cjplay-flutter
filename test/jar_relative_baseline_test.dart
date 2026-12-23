import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/script_runtime.dart';
import 'package:lai_cui_ba/services/source_host.dart';
import 'package:path/path.dart' as p;

/// A jar host that only records what [ScriptRuntime] binds to it.
class _RecordingJarHost extends SourceHost {
  _RecordingJarHost()
    : super(executable: '', script: '', label: 'jar-test');

  String? boundJar;
  String? boundApi;
  String? originSubscription;

  @override
  void bind(String key, {String jar = '', String api = ''}) {
    boundJar = jar;
    boundApi = api;
  }

  @override
  void bindOrigin(String key, {String subscription = ''}) {
    originSubscription = subscription;
  }

  @override
  Future<void> start({int dartPort = 0}) async {}

  @override
  Future<String?> ping() async => 'test';

  @override
  Future<String> call({
    required String key,
    required String path,
    required String method,
    String ext = '',
    List<Object?> args = const [],
    Duration? timeout,
  }) async => '{}';

  @override
  Future<void> stop() async {}
}

const _digest = '0123456789abcdef0123456789abcdef';
const _jarSite = SiteInfo(key: 'k1', name: 'jar 站', api: 'csp_Demo');

ScriptRuntime _runtime(
  _RecordingJarHost host, {
  Future<String?> Function(SourceInfo source)? resolver,
}) => ScriptRuntime(
  pythonPath: '',
  hostScript: '',
  cacheDir: Directory.systemTemp,
  hostFactory: (kind) => kind == 'jar' ? host : null,
  jarAvailable: true,
  spiderResolver: resolver,
);

void main() {
  test('本地配置里的相对 spider 快照保留原始空格与中文路径', () async {
    final host = _RecordingJarHost();
    final runtime = _runtime(host);
    addTearDown(runtime.dispose);
    final dir = p.join(Directory.systemTemp.path, '我的 配置');
    final source = SourceInfo(
      id: 's1',
      type: 'tvbox',
      name: '本地源',
      url: p.join(dir, 'config.json'),
      spider: './spider.jar;md5;$_digest',
    );

    final result = await runtime.sourceFor(source: source, site: _jarSite);

    expect(result, isNotNull);
    expect(host.boundJar, '${p.join(dir, 'spider.jar')};md5;$_digest');
    expect(host.boundApi, 'csp_Demo');
    expect(host.originSubscription, p.join(dir, 'config.json'));
  });

  test('订阅刷新失败时相对 spider 快照按订阅 URL 解析为绝对地址', () async {
    final host = _RecordingJarHost();
    final runtime = _runtime(host, resolver: (source) async => null);
    addTearDown(runtime.dispose);
    const source = SourceInfo(
      id: 's2',
      type: 'tvbox',
      name: '远程源',
      url: 'https://example.com/sub/config.json',
      spider: './spider.jar;md5;$_digest',
    );

    final result = await runtime.sourceFor(source: source, site: _jarSite);

    expect(result, isNotNull);
    expect(
      host.boundJar,
      'https://example.com/sub/spider.jar;md5;$_digest',
    );
    expect(host.originSubscription, 'https://example.com/sub/config.json');
  });
}
