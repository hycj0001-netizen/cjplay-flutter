import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/cms_source.dart';

/// A loopback CMS interface: the same four `ac` queries a MoonTV `api_site`
/// entry serves in the wild, exercised through the real HTTP client so URL
/// construction and error handling are covered, not just the mapping.
void main() {
  HttpServer? server;
  late String base;
  CmsSource? client;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server!.port}';
  });

  tearDown(() async {
    client?.close();
    client = null;
    await server?.close(force: true);
    server = null;
  });

  void serve(void Function(HttpRequest) handler) {
    server!.listen(handler);
  }

  void respond(HttpRequest request, Object body, {int status = 200}) {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    request.response.close();
  }

  SiteInfo site() => SiteInfo(
    key: 'api_1',
    name: '测试资源',
    type: 'cms',
    api: '$base/api.php/provide/vod',
  );

  Map<String, dynamic> vod({
    int id = 1,
    String title = '测试影片',
    int typeId = 10,
    String typeName = '电影',
  }) => {
    'vod_id': id,
    'vod_name': title,
    'type_id': typeId,
    'type_name': typeName,
    'vod_remarks': '更新至02集',
    'vod_play_from': '主线路',
    'vod_play_url':
        '第01集\$https://cdn.example/$id-a.m3u8#'
        '第02集\$https://cdn.example/$id-b.m3u8',
  };

  test('recognises a CMS site by type and by interface shape', () {
    expect(CmsSource.isCmsSite(site()), isTrue);
    expect(
      CmsSource.isCmsSite(
        const SiteInfo(
          key: 'x',
          name: 'X',
          type: '1',
          api: 'https://a.example/api.php/provide/vod',
        ),
      ),
      isTrue,
    );
    expect(
      CmsSource.isCmsSite(
        const SiteInfo(key: 'y', name: 'Y', api: 'csp_Spider'),
      ),
      isFalse,
    );
  });

  test('standard class answers become categories', () async {
    serve((request) {
      expect(request.uri.queryParameters['ac'], 'class');
      respond(request, {
        'class': [
          {'type_id': 10, 'type_name': '电影'},
          {'type_id': 20, 'type_name': '剧集'},
        ],
      });
    });
    client = CmsSource(site());
    final home = await client!.homeFull();
    expect(home, isNotNull);
    expect(home!.classes.map((c) => c.name), ['电影', '剧集']);
    expect(home.classes.first.typeId, '10');
  });

  test('a class call answered with vod rows still yields categories', () async {
    serve((request) {
      respond(request, {
        'list': [
          vod(id: 1, typeId: 10, typeName: '电影'),
          vod(id: 2, typeId: 10, typeName: '电影'),
          vod(id: 3, typeId: 20, typeName: '剧集'),
        ],
      });
    });
    client = CmsSource(site());
    final home = await client!.homeFull();
    expect(home!.classes.map((c) => c.name), ['电影', '剧集']);
  });

  test('category rows keep play lines and carry the site key', () async {
    serve((request) {
      final query = request.uri.queryParameters;
      expect(query['ac'], 'detail');
      expect(query['t'], '10');
      expect(query['pg'], '2');
      respond(request, {
        'page': 2,
        'pagecount': 5,
        'total': 42,
        'list': [vod(id: 172436)],
      });
    });
    client = CmsSource(site());
    final page = await client!.category('10', page: '2');
    expect(page.page, 2);
    expect(page.pageCount, 5);
    expect(page.total, 42);
    expect(page.items.single.id, '172436');
    expect(page.items.single.siteKey, 'api_1');
    expect(page.items.single.playLines.single.episodes.first.url,
        'https://cdn.example/172436-a.m3u8');
  });

  test('category retries with tid when the interface only reads tid', () async {
    final queries = <Map<String, String>>[];
    serve((request) {
      final query = request.uri.queryParameters;
      queries.add(query);
      // 电影天堂 answers with an empty list when `t` is present; only `tid`
      // returns rows. Sending both still fails because it prefers `t`.
      final rows = query.containsKey('t')
          ? <Map<String, dynamic>>[]
          : [vod(id: 172436)];
      respond(request, {'list': rows});
    });
    client = CmsSource(site());
    final page = await client!.category('1');

    expect(page.items, hasLength(1));
    expect(queries, hasLength(2));
    expect(queries.first['t'], '1');
    expect(queries.first.containsKey('tid'), isFalse);
    expect(queries.last['tid'], '1');
    expect(queries.last.containsKey('t'), isFalse);
  });

  test('detail resolves a final stream URL without a second call', () async {
    var calls = 0;
    serve((request) {
      calls++;
      expect(request.uri.queryParameters['ac'], 'detail');
      expect(request.uri.queryParameters['ids'], '172436');
      respond(request, {'list': [vod(id: 172436)]});
    });
    client = CmsSource(site());
    final item = await client!.detail('172436');
    expect(item, isNotNull);
    expect(calls, 1);
    final target = await client!.playTarget(item!, nid: 1);
    expect(calls, 1, reason: 'the play URL came from the detail response');
    expect(target!.url, 'https://cdn.example/172436-b.m3u8');
    expect(target.headers, isEmpty);
  });

  test('search sends wd and applies strict at the caller', () async {
    serve((request) {
      final query = request.uri.queryParameters;
      expect(query['ac'], 'list');
      expect(query['wd'], '流浪地球');
      respond(request, {
        'list': [
          vod(id: 1, title: '流浪地球'),
          vod(id: 2, title: '流浪地球2'),
        ],
      });
    });
    client = CmsSource(site());
    final page = await client!.search('流浪地球');
    expect(page.items, hasLength(2));
  });

  test('a failed HTTP call reports why instead of throwing', () async {
    serve((request) {
      respond(request, 'nope', status: 503);
    });
    client = CmsSource(site());
    expect(await client!.homeFull(), isNull);
    expect(client!.lastError, contains('503'));
  });

  test('probe counts titles it actually saw', () async {
    serve((request) {
      final ac = request.uri.queryParameters['ac'];
      if (ac == 'class') {
        respond(request, {
          'class': [
            {'type_id': 10, 'type_name': '电影'},
            {'type_id': 20, 'type_name': '剧集'},
          ],
        });
        return;
      }
      respond(request, {
        'list': [vod(id: 1), vod(id: 2)],
      });
    });
    client = CmsSource(site());
    final report = await client!.probe(siteCount: 3);
    expect(report.ok, isTrue, reason: report.error);
    expect(report.showCount, 2);
    expect(report.movieCount, 4);
    expect(report.siteCount, 3);
  });

  test('a site with no class and empty rows says so rather than inventing rails', () async {
    serve((request) {
      respond(request, {'list': []});
    });
    client = CmsSource(site());
    final feed = await CmsCatalogue(client!).load();
    expect(feed.ok, isTrue);
    expect(feed.sections, isEmpty);
    expect(feed.note, contains('没有推荐内容'));
  });
}
