import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/cat_bundle.dart';
import 'package:lai_cui_ba/services/runtime_paths.dart';
import 'package:lai_cui_ba/services/spider_session.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 只按地址新增的猫源没有站点，卡片显示「待联网拉取」；检测原本因为站点为空
/// 直接失败，永远走不到联网那一步。这里验证检测会先从订阅里解析站点写回。
void main() {
  group('parseCatSites', () {
    test('reads content sites, skips config/webpage, decodes escapes', () {
      final sites = parseCatSites(
        'meta:{key:"fixture",name:"\u5939\u5177",type:3};'
        'meta:{key:"baseset",name:"设",type:3};'
        'meta:{key:"webpage",name:"网页",type:7};'
        'meta:{key:"jianpian",name:"\u300C\u76D8\u300D\u591A\u591A",type:3};',
      );

      expect(sites.map((s) => s.key), ['nodejs_fixture', 'nodejs_jianpian']);
      expect(sites.first.name, '夹具');
      expect(sites.last.name, '「盘」多多');
      expect(sites.every((s) => s.type == '3'), isTrue);
    });

    test('dedupes repeated keys and tolerates \\xNN escapes', () {
      final sites = parseCatSites(
        'meta:{key:"a",name:"A\\xB2",type:3};'
        'meta:{key:"a",name:"again",type:3};',
      );
      expect(sites.length, 1);
      expect(sites.single.name, 'A²');
    });

    test('decodes ES6 brace escapes \\u{...} including emoji', () {
      // A real subscription (4TVBox/Cat) names sites with \u{1F349}-style
      // escapes. The old \\uXXXX-only decoder fell through to the single-char
      // branch, then int.parse('') threw and every site was lost.
      final sites = parseCatSites(
        'meta:{key:"melon",name:"\\u6708\\u4F6C\\u{1F349}\\u74DC",type:3};'
        'meta:{key:"robot",name:"\\u{1F916}\\u7231\\u770B",type:3};'
        'meta:{key:"hi",name:"\\u{1F4FA}\\u9891\\u9053",type:3};',
      );
      expect(sites.map((s) => s.key), [
        'nodejs_melon',
        'nodejs_robot',
        'nodejs_hi',
      ]);
      expect(sites[0].name, '月佬🍉瓜');
      expect(sites[1].name, '🤖爱看');
      expect(sites[2].name, '📺频道');
    });

    test('an out-of-range escape is dropped instead of throwing', () {
      // The escape comes from a downloaded file. `int.parse` throws on an
      // oversized run of hex digits and `String.fromCharCodes` throws past
      // U+10FFFF; either one used to take the whole site list down, and the
      // ZIP scanner has no handler around it.
      final sites = parseCatSites(
        'meta:{key:"a",name:"ok\\u{110000}end",type:3};'
        'meta:{key:"b",name:"x\\u{FFFFFFFFFFFFFFFFFFFFFF}y",type:3};'
        'meta:{key:"c",name:"plain",type:3};',
      );

      expect(sites.map((s) => s.key), ['nodejs_a', 'nodejs_b', 'nodejs_c']);
      expect(sites[0].name, 'okend');
      expect(sites[1].name, 'xy');
    });

    test('no meta blocks means an empty list', () {
      expect(parseCatSites('module.exports = { start };'), isEmpty);
    });
  });

  final runtime = RuntimePaths.resolve();
  final ready = runtime?.available ?? false;

  group('检测拉取空站点猫源（夹具订阅，真起 node）', () {
    HttpServer? server;
    Directory? root;
    SpiderSession? session;
    late String url;

    setUpAll(() async {
      final rt = runtime!;
      final fixtures = Directory(
        p.join(Directory.current.path, 'test', 'fixtures', 'cat_source'),
      );
      final indexJs = File(p.join(fixtures.path, 'index.js')).readAsBytesSync();
      final configJs = File(
        p.join(fixtures.path, 'index.config.js'),
      ).readAsBytesSync();
      final md5 = crypto.md5.convert(indexJs).toString();

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server!.listen((request) {
        final response = request.response;
        switch (request.uri.path) {
          case '/index.js.md5':
            response.write(md5);
          case '/index.js':
            response.add(indexJs);
          case '/index.config.js':
            response.add(configJs);
          default:
            response.statusCode = HttpStatus.notFound;
        }
        response.close();
      });
      url = 'http://127.0.0.1:${server!.port}/index.js.md5';

      root = Directory.systemTemp.createTempSync('lcb-sites-');
      session = SpiderSession(
        nodePath: rt.node,
        hostScript: rt.hostScript,
        bundleRoot: root!,
      );
    });

    tearDownAll(() async {
      await session?.close();
      await server?.close(force: true);
      if (root != null && root!.existsSync()) root!.deleteSync(recursive: true);
    });

    test('resolveSites parses the subscription without booting node', () async {
      final result = await session!.resolveSites(url);
      expect(result.ok, isTrue, reason: result.error);
      expect(result.sites.map((s) => s.key), contains('nodejs_fixture'));
      expect(result.sites.map((s) => s.key), isNot(contains('nodejs_webpage')));
    });

    test('probe of an address-only source writes the sites back', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.spider = session;
      final id = await store.addSource(
        SourceInfo(
          id: 'addr-only',
          type: 'js',
          name: '只有地址',
          url: url,
        ),
      );

      final report = await store.probeSource(
        store.sources.firstWhere((s) => s.id == id),
        url,
      );

      expect(report.ok, isTrue, reason: report.error);
      final updated = store.sources.firstWhere((s) => s.id == id);
      expect(updated.sites.map((s) => s.key), contains('nodejs_fixture'));
      expect(
        updated.searchableSites,
        isNotEmpty,
        reason: '检测后卡片不该再显示「待联网拉取」',
      );
      expect(report.siteCount, updated.searchableSites.length);
    });

    test('probe corrects stale sites from the subscription, keeping disabled flags', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.spider = session;
      final id = await store.addSource(
        SourceInfo(
          id: 'stale-sites',
          type: 'js',
          name: '串了旧站点的源',
          url: url,
          // 站点名串到了别的订阅上，这些 key 在夹具 bundle 里并不存在。
          sites: const [
            SiteInfo(key: 'nodejs_wrong_a', name: '错的 A'),
            SiteInfo(key: 'nodejs_wrong_b', name: '错的 B'),
          ],
          homeSite: 'nodejs_wrong_a',
        ),
      );

      final report = await store.probeSource(
        store.sources.firstWhere((s) => s.id == id),
        url,
      );

      expect(report.ok, isTrue, reason: report.error);
      final updated = store.sources.firstWhere((s) => s.id == id);
      final keys = updated.sites.map((s) => s.key).toList();
      expect(keys, contains('nodejs_fixture'));
      expect(keys, isNot(contains('nodejs_wrong_a')));
      expect(keys, isNot(contains('nodejs_wrong_b')));
      // homeSite 指向已被移除的站点时，探测退回第一个站点仍能出结果。
      expect(updated.searchableSites, isNotEmpty);
    });

    test('probe keeps a manually disabled site disabled after resync', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.spider = session;
      final id = await store.addSource(
        SourceInfo(
          id: 'disabled-site',
          type: 'js',
          name: '禁用过站点的源',
          url: url,
          sites: const [
            SiteInfo(key: 'nodejs_fixture', name: '夹具', enabled: false),
          ],
        ),
      );

      await store.probeSource(
        store.sources.firstWhere((s) => s.id == id),
        url,
      );

      final updated = store.sources.firstWhere((s) => s.id == id);
      final fixture = updated.sites.firstWhere((s) => s.key == 'nodejs_fixture');
      expect(fixture.enabled, isFalse, reason: '重新解析不该冲掉用户的禁用');
    });
  }, skip: ready ? false : '缺少 assets/runtime/node 时跳过（先跑 tool/sync_runtime.sh）');
}
