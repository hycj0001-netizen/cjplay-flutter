import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/cms_source.dart';
import 'package:lai_cui_ba/services/play_target.dart';
import 'package:lai_cui_ba/services/source_probe.dart';
import 'package:lai_cui_ba/services/spider_client.dart';
import 'package:lai_cui_ba/services/store.dart';

/// A CMS source has to behave like any other source once parsed: one site key
/// selects it for browse, detail, search and play. A fake client keeps this
/// test about the store's routing, not about HTTP (covered in cms_source_test).
class FakeCmsSource extends CmsSource {
  FakeCmsSource(super.site);

  static MediaItem item() => const MediaItem(
    id: '172436',
    title: 'CMS 详情',
    siteKey: 'api_1',
    playLines: [
      PlayLine(
        name: '主线路',
        episodes: [
          PlayEpisode(label: '第01集', url: 'https://cdn.example/a.m3u8'),
        ],
      ),
    ],
  );

  @override
  Future<SpiderHome?> homeFull() async => const SpiderHome(
    classes: [
      SpiderClass(typeId: '10', name: '电影'),
    ],
  );

  @override
  Future<SpiderList> category(
    String tid, {
    String page = '1',
    Map<String, String> filters = const {},
  }) async => SpiderList(
    items: [item()],
    page: 1,
    pageCount: 1,
    total: 1,
  );

  @override
  Future<SpiderList> search(
    String keyword, {
    String page = '1',
    bool strict = false,
  }) async => SpiderList(items: [item()], page: 1, pageCount: 1, total: 1);

  @override
  Future<MediaItem?> detail(String vodId) async => item();

  @override
  Future<PlayTarget?> playTarget(
    MediaItem item, {
    String? flag,
    int? nid,
  }) async => PlayTarget(url: 'https://cdn.example/fake.m3u8');

  @override
  Future<ProbeReport> probe({int siteCount = 0}) async => ProbeReport(
    latencyMs: 3,
    movieCount: 5,
    showCount: 1,
    siteCount: siteCount,
  );

  @override
  void close() {}
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    AppStore.seedSampleUserData = false;
    SharedPreferences.setMockInitialValues({});
  });

  Future<AppStore> store() async {
    final app = await AppStore.load();
    app.cmsClientBuilder = FakeCmsSource.new;
    final id = await app.addSource(
      const SourceInfo(
        id: 'cms-1',
        type: 'tvbox',
        name: '测试 CMS',
        url: 'https://example.com/config.json',
        sites: [
          SiteInfo(
            key: 'api_1',
            name: '甲资源',
            type: 'cms',
            api: 'https://a.example/api.php/provide/vod',
          ),
        ],
        homeSite: 'api_1',
      ),
    );
    await app.selectSource(id);
    return app;
  }

  test('detail and play go through the CMS site behind the item', () async {
    final app = await store();
    final full = await app.detailReal(
      const MediaItem(id: '172436', title: '列表行', siteKey: 'api_1'),
    );
    expect(full?.title, 'CMS 详情');
    final target = await app.playTargetReal(full!, nid: 0);
    expect(target?.url, 'https://cdn.example/fake.m3u8');
  });

  test('category rows keep the CMS site key for later detail lookups', () async {
    final app = await store();
    final page = await app.categoryPageReal('10');
    expect(page.error, isNull);
    expect(page.items.single.siteKey, 'api_1');
  });

  test('search fans out over CMS sites', () async {
    final app = await store();
    expect(app.canSearchReal, isTrue);
    final groups = await app.searchRealStream('测试')!.toList();
    expect(groups, hasLength(1));
    expect(groups.single.site, '甲资源');
    expect(groups.single.items.single.id, '172436');
  });

  test('probe writes real CMS counts onto the source card', () async {
    final app = await store();
    final report = await app.probeSource(app.currentSource!, '');
    expect(report.ok, isTrue);
    expect(report.movieCount, 5);
    final saved = app.sources.firstWhere((source) => source.id == 'cms-1');
    expect(saved.movieCount, 5);
    expect(saved.showCount, 1);
  });
}
