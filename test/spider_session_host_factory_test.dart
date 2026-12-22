import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/cat_control.dart';
import 'package:lai_cui_ba/services/spider_session.dart';

class FakeControl implements CatControl {
  FakeControl(this.loadPort);

  final int loadPort;
  final calls = <String>[];

  @override
  bool get isRunning => true;

  @override
  Future<int> start({int controlPort = 0}) async {
    calls.add('start');
    return controlPort;
  }

  @override
  Future<int> loadSource(String id, String dir) async {
    calls.add('load:$id');
    return loadPort;
  }

  @override
  Future<void> unloadSource(String id) async {
    calls.add('unload:$id');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }
}

void main() {
  test('SpiderSession 通过注入的 CatControl（Android 宿主）加载源并查询', () async {
    final bundleRoot = Directory.systemTemp.createTempSync('lcb-cat-factory');
    HttpServer? bundleServer;
    HttpServer? spiderServer;
    addTearDown(() async {
      await bundleServer?.close(force: true);
      await spiderServer?.close(force: true);
      bundleRoot.deleteSync(recursive: true);
    });

    // Serves both the md5 subscription and the JS bundle over loopback.
    bundleServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const js = 'module.exports = { start(){} };';
    final md5 = md5Hex(utf8.encode(js));
    bundleServer.listen((request) {
      final path = request.uri.path;
      if (path.endsWith('.md5')) {
        request.response.write(md5);
      } else if (path.endsWith('/index.js')) {
        request.response.write(js);
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      request.response.close();
    });
    final base = 'http://127.0.0.1:${bundleServer.port}/bundle/douer';

    // The source HTTP port the fake host hands back.
    spiderServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    spiderServer.listen((request) {
      request.response.headers.contentType = ContentType.json;
      // homeFull needs a `class` key or it reports "没答上来" (null).
      request.response.write(jsonEncode({
        'class': [
          {'type_id': '1', 'type_name': '电影'},
        ],
        'filters': {},
      }));
      request.response.close();
    });

    final fake = FakeControl(spiderServer.port);
    final session = SpiderSession(
      nodePath: '',
      hostScript: '',
      bundleRoot: bundleRoot,
      hostFactory: () => fake,
    );

    final ok = await session.ensureLoaded(
      id: 'douer',
      md5Url: '$base/index.js.md5',
    );
    expect(ok, isTrue);
    expect(fake.calls, contains('start'));
    expect(fake.calls, contains('load:douer'));

    final home = await session.home(
      sourceId: 'douer',
      md5Url: '$base/index.js.md5',
      site: const SiteInfo(key: 'nodejs_jianpian', name: '荐片', type: '3'),
    );
    expect(home, isNotNull);
    await session.close();
    expect(fake.calls, contains('stop'));
  });
}

String md5Hex(List<int> bytes) => md5.convert(bytes).toString();
