import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/source_dialogs.dart';

/// 「重新检测」必须问线路现在给什么，而不是拿上次存下来的站点清单再跑一遍。
///
/// 真实例子：uzVideo 订阅早先存了 27 个 ghp.ci 脚本站点，线路后来换成普通
/// CMS 接口；只跑旧清单就会一直报「下载源文件失败」，而这次检测其实根本
/// 没有读过那条线路。
void main() {
  const staleApi =
      'https://ghp.ci/https://raw.githubusercontent.com/yswag/uzVideo/main/js/spider/a.js';

  setUp(() {
    AppStore.seedSampleUserData = false;
    SharedPreferences.setMockInitialValues({});
  });

  Future<(AppStore, String, int)> storeWithStaleSites() async {
    final store = await AppStore.load();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final port = server.port;
    server.listen((request) async {
      if (request.uri.path == '/config.json') {
        request.response.headers.contentType = ContentType.json;
        // Same key as the stored site, so the disabled choice must survive.
        request.response.add(
          utf8.encode(
            '[{"name":"old","api":"http://127.0.0.1:$port/api.php/provide/vod/"}]',
          ),
        );
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final id = await store.addSource(
      SourceInfo(
        id: 'stale-uz',
        type: 'tvbox',
        name: 'uz线路',
        url: 'http://127.0.0.1:$port/config.json',
        homeSite: 'old',
        sites: [
          const SiteInfo(key: 'old', name: '旧脚本', api: staleApi, enabled: false),
        ],
      ),
    );
    return (store, id, port);
  }

  test('重新检测先重读线路，站点换成这次配置里的那批', () async {
    final (store, id, _) = await storeWithStaleSites();
    final source = store.sources.firstWhere((s) => s.id == id);

    final result = await probeSourceQuietly(store, source);

    expect(result.ok, isTrue, reason: result.line);
    expect(result.line, contains('1 个站点'));
    final saved = store.sources.firstWhere((s) => s.id == id);
    expect(saved.sites, hasLength(1));
    expect(saved.sites.single.api, contains('/api.php/provide/vod/'));
    expect(saved.sites.single.api, isNot(staleApi));
    expect(
      saved.sites.single.enabled,
      isFalse,
      reason: '用户关掉的站点不能因为重新拉配置就被打开',
    );
  });

  Future<(AppStore, String, HttpServer)> storeWithFreshConfig(
    String configBody, {
    String oldSpider = '',
  }) async {
    final store = await AppStore.load();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final port = server.port;
    server.listen((request) async {
      if (request.uri.path == '/config.json') {
        request.response.headers.contentType = ContentType.json;
        request.response.add(utf8.encode(configBody));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final id = await store.addSource(
      SourceInfo(
        id: 'fresh-tvbox',
        type: 'tvbox',
        name: '新加的源',
        url: 'http://127.0.0.1:$port/config.json',
        spider: oldSpider,
      ),
    );
    return (store, id, server);
  }

  test('新加的 URL 源首次检测把配置里的 jar 地址一起存下来', () async {
    const jar = 'https://example.com/spider.jpg;md5;abc123';
    final (store, id, _) = await storeWithFreshConfig(
      '{"spider":"$jar","sites":[{"key":"s1","name":"站点","api":"csp_X"}]}',
    );
    final source = store.sources.firstWhere((s) => s.id == id);

    final result = await probeSourceQuietly(store, source);

    expect(result.ok, isTrue, reason: result.line);
    final saved = store.sources.firstWhere((s) => s.id == id);
    expect(saved.sites, hasLength(1));
    expect(
      saved.spider,
      jar,
      reason: '检测填好了站点却丢了 spider，详情页会报「缺少 jar 地址」',
    );
  });

  test('新配置没有 spider 时保留源上已有的 jar 地址', () async {
    const oldJar = 'https://example.com/old.jpg;md5;old';
    final (store, id, _) = await storeWithFreshConfig(
      '{"sites":[{"key":"s1","name":"站点","api":"csp_X"}]}',
      oldSpider: oldJar,
    );
    final source = store.sources.firstWhere((s) => s.id == id);

    await probeSourceQuietly(store, source);

    expect(
      store.sources.firstWhere((s) => s.id == id).spider,
      oldJar,
      reason: '新文档没声明 spider 不该把已有的 jar 地址清掉',
    );
  });

  test('线路拉不到时说线路失败，不拿旧脚本站点继续跑', () async {
    final store = await AppStore.load();
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final deadPort = probe.port;
    await probe.close();
    final id = await store.addSource(
      SourceInfo(
        id: 'dead-line',
        type: 'tvbox',
        name: 'uz线路',
        url: 'http://127.0.0.1:$deadPort/config.json',
        homeSite: 'old',
        sites: [
          const SiteInfo(key: 'old', name: '旧脚本', api: staleApi, enabled: false),
        ],
      ),
    );
    final source = store.sources.firstWhere((s) => s.id == id);

    final result = await probeSourceQuietly(store, source);

    expect(result.ok, isFalse);
    expect(result.line, contains('uz线路'));
    expect(result.line, isNot(contains('ghp.ci')));
  });
}
