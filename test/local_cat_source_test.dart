import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/search_state.dart'
    show SearchUnavailableReason;
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/cat_control.dart';
import 'package:lai_cui_ba/services/spider_session.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 本地导入的 file:// 猫源回归：详情、分类、搜索、播放、筛选面板都必须沿用
/// 首页的 spiderAddressOf 地址口径，不再被只认 http(s) 的 _jsSource 挡掉；
/// folder 二级列表按卡片所属站点取，并标回该站点 key。
void main() {
  HttpServer? spiderServer;
  Directory? bundleDir;
  late AppStore store;
  late SpiderSession session;
  late _FakeControl control;
  late final List<String> requests = [];
  late final List<String> actions = [];

  setUp(() async {
    requests.clear();
    actions.clear();
    spiderServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    spiderServer!.listen((request) async {
      final path = request.uri.path;
      final body = await utf8.decoder.bind(request).join();
      requests.add(path);
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (path.endsWith('/home')) {
        response.write(jsonEncode({
          'class': [
            {'type_id': '1', 'type_name': '电影'},
          ],
          'filters': {
            '1': [
              {
                'key': 'class',
                'name': '类型',
                'value': [
                  {'n': '全部', 'v': ''},
                  {'n': '喜剧', 'v': '喜剧'},
                ],
              },
            ],
          },
        }));
      } else if (path.endsWith('/detail')) {
        response.write(jsonEncode({
          'list': [
            {
              'vod_id': 'v1',
              'vod_name': '详情片',
              'vod_play_from': '线路A',
              'vod_play_url': '正片\$https://cdn.example/v1.m3u8',
            },
          ],
        }));
      } else if (path.endsWith('/search')) {
        response.write(jsonEncode({
          'page': 1,
          'pagecount': 1,
          'total': 1,
          'list': [
            {'vod_id': 's1', 'vod_name': '搜索片'},
          ],
        }));
      } else if (path.endsWith('/play')) {
        response.write(
          jsonEncode({'url': 'https://cdn.example/play.m3u8'}),
        );
      } else if (path.endsWith('/category')) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final tid = '${json['id'] ?? ''}';
        actions.add('$path:$tid');
        response.write(jsonEncode({
          'page': 1,
          'pagecount': 1,
          'total': 1,
          'list': [
            if (tid == 'folder-1')
              {'vod_id': 'child-1', 'vod_name': '子视频'}
            else
              {'vod_id': 'cat-$tid', 'vod_name': '分类片'},
          ],
        }));
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });

    bundleDir = Directory.systemTemp.createTempSync('lcb-local-cat-');
    File(
      '${bundleDir!.path}${Platform.pathSeparator}index.js',
    ).writeAsStringSync('module.exports = { start(){} };');
    final fileUrl = Uri.file(
      '${bundleDir!.path}${Platform.pathSeparator}index.js',
    ).toString();

    SharedPreferences.setMockInitialValues({'seeded': true});
    store = await AppStore.load();
    control = _FakeControl(spiderServer!.port);
    session = SpiderSession(
      nodePath: '',
      hostScript: '',
      bundleRoot: bundleDir!,
      hostFactory: () => control,
    );
    store.spider = session;
    await store.addSource(
      SourceInfo(
        id: 'local-cat',
        type: 'cat',
        name: '本地猫源',
        url: fileUrl,
        homeSite: 'nodejs_a',
        sites: const [
          SiteInfo(key: 'nodejs_a', name: '甲站', type: '3', api: 'a'),
          SiteInfo(
            key: 'nodejs_b',
            name: '乙站',
            type: '3',
            api: 'b',
            enabled: false,
          ),
        ],
      ),
    );
    await store.selectSource('local-cat');
  });

  tearDown(() async {
    store.spider = null;
    await session.close();
    await spiderServer?.close(force: true);
    if (bundleDir != null && bundleDir!.existsSync()) {
      bundleDir!.deleteSync(recursive: true);
    }
  });

  test('file:// 猫源能搜、能看详情、能播（不再被 _jsSource 挡掉）', () async {
    expect(store.hasSpiderHome, isTrue);
    expect(store.searchUnavailableReason, SearchUnavailableReason.none);

    final searched = await store.searchReal('关键词');
    expect(searched?.error, isNull);
    expect(searched?.total, 1);
    expect(searched?.groups.single.items.single.title, '搜索片');
    expect(requests, contains('/spider/a/3/search'));

    final stream = store.searchRealStream('关键词');
    expect(stream, isNotNull);
    final groups = await stream!.toList();
    expect(groups.single.items.single.title, '搜索片');

    final detail = await store.detailReal(
      const MediaItem(id: 'v1', title: '详情片', siteKey: 'nodejs_a'),
    );
    expect(detail, isNotNull);
    expect(detail!.playLines.single.episodes.single.url, contains('v1.m3u8'));
    expect(requests, contains('/spider/a/3/detail'));
    expect(control.loads, contains('local-cat'));

    final target = await store.playTargetReal(
      const MediaItem(id: 'v1', title: '详情片', siteKey: 'nodejs_a'),
      flag: '线路A',
      nid: 0,
    );
    expect(target?.url, 'https://cdn.example/play.m3u8');
    expect(requests, contains('/spider/a/3/play'));

    final classes = await store.homeCategoriesReal();
    expect(classes.single.name, '电影');
    final home = await store.browseHome();
    expect(home?.classes.single.name, '电影');
    expect(home?.filters['1'], isNotNull);
  });

  test('folder 二级列表按卡片所属站点取，并标回该站点 key', () async {
    final page = await store.categoryPageReal(
      'folder-1',
      siteKey: 'nodejs_b',
    );
    expect(page.ok, isTrue);
    expect(page.items.single.title, '子视频');
    expect(page.items.single.siteKey, 'nodejs_b');
    expect(requests, contains('/spider/b/3/category'));
    expect(actions, contains('/spider/b/3/category:folder-1'));
    // 主机按当前源 id 加载；不是把当前源错写成别的。
    expect(control.loads, everyElement('local-cat'));
  });

  test('categoryReal 同样认 file:// 地址并沿用首页站点', () async {
    final items = await store.categoryReal('folder-1');
    expect(items.single.title, '子视频');
    expect(items.single.siteKey, 'nodejs_a');
    expect(requests, contains('/spider/a/3/category'));
    expect(actions, contains('/spider/a/3/category:folder-1'));
  });

  test('没有猫源宿主时仍判为缺少运行时', () async {
    store.spider = null;
    expect(
      store.searchUnavailableReason,
      SearchUnavailableReason.missingRuntime,
    );
  });
}

class _FakeControl implements CatControl {
  _FakeControl(this.port);

  final int port;
  final List<String> loads = [];

  @override
  bool get isRunning => true;

  @override
  Future<int> start({int controlPort = 0}) async => controlPort;

  @override
  Future<int> loadSource(String id, String dir) async {
    loads.add(id);
    return port;
  }

  @override
  Future<void> unloadSource(String id) async {}

  @override
  Future<void> stop() async {}
}
