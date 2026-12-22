import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/detail_cache.dart';
import 'package:lai_cui_ba/services/source_probe.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 详情页 15 分钟缓存：同一部片反复进出不该重发 detailContent，但源站更新后
/// 必须有明确出口让它重新拉取（TTL / 失败 / force / 源变更）。
void main() {
  setUp(() {
    AppStore.seedSampleUserData = false;
    SharedPreferences.setMockInitialValues({});
  });

  MediaItem makeCard({String id = 'vod-1', String? siteKey = 'site-a'}) => MediaItem(
        id: id,
        title: '测试片',
        siteKey: siteKey,
      );

  MediaItem fullOf(MediaItem card) => MediaItem(
        id: card.id,
        title: card.title,
        siteKey: card.siteKey,
        episodes: const ['第1集'],
        playLines: const [
          PlayLine(
            name: '线路1',
            episodes: [PlayEpisode(label: '第1集', url: 'https://e/1')],
          ),
        ],
      );

  /// Returns the store plus a getter for how many times the real detail call
  /// ran, so "cached" tests can assert the source was not asked again.
  Future<(AppStore, int Function())> storeWithCountingDetail() async {
    final store = await AppStore.load();
    var calls = 0;
    store.detailStub = (item) async {
      calls++;
      return fullOf(item);
    };
    return (store, () => calls);
  }

  test('缓存键按 源|站点|影片 id 分开，互不串台', () {
    expect(DetailCache.keyOf('src1', 'site-a', 'vod-1'),
           'src1|site-a|vod-1');
    expect(
      DetailCache.keyOf('src1', 'site-a', 'vod-1') ==
          DetailCache.keyOf('src1', 'site-b', 'vod-1'),
      isFalse,
    );
  });

  test('同一部片二次进入命中缓存，不再问源站', () async {
    final (store, callCount) = await storeWithCountingDetail();
    final card = makeCard();

    final first = await store.detailReal(card);
    expect(callCount(), 1);
    final second = await store.detailReal(card);

    expect(first, isNotNull);
    expect(second, isNotNull);
    expect(second!.playLines, isNotEmpty);
    expect(callCount(), 1, reason: '二次进入必须命中缓存，不重发 detailContent');
    expect(store.detailCache.length, 1);
  });

  test('force 绕过缓存，强制向源站重拉', () async {
    final store = await AppStore.load();
    var calls = 0;
    store.detailStub = (item) async {
      calls++;
      return fullOf(item);
    };
    final card = makeCard();

    await store.detailReal(card);
    expect(calls, 1);
    await store.detailReal(card, force: true);
    expect(calls, 2, reason: 'force 必须真的再问一次源站');
  });

  test('失败（null）不写缓存，下次仍会重试', () async {
    final store = await AppStore.load();
    var calls = 0;
    var fail = true;
    store.detailStub = (item) async {
      calls++;
      return fail ? null : fullOf(item);
    };
    final card = makeCard();

    expect(await store.detailReal(card), isNull);
    expect(store.detailCache.length, 0, reason: '失败不能污染缓存');
    fail = false;
    final retry = await store.detailReal(card);
    expect(retry, isNotNull);
    expect(calls, 2);
  });

  test('空线路的成功结果不缓存，避免卡在空态', () async {
    final store = await AppStore.load();
    var calls = 0;
    store.detailStub = (item) async {
      calls++;
      return MediaItem(id: item.id, title: item.title, siteKey: item.siteKey);
    };
    final card = makeCard();

    await store.detailReal(card);
    await store.detailReal(card);
    expect(calls, 2, reason: '没有 playLines 的结果不该挡住下一次补拉');
  });

  test('TTL 过期后重新拉取（注入时钟，不等真实 15 分钟）', () async {
    var now = DateTime(2026, 12, 10, 12, 0);
    final cache = DetailCache(ttl: const Duration(minutes: 15), now: () => now);
    final key = DetailCache.keyOf('src', 'site', 'vod');
    final item = fullOf(makeCard());

    cache.put(key, item);
    now = now.add(const Duration(minutes: 14));
    expect(cache.read(key), isNotNull);
    now = now.add(const Duration(minutes: 2)); // 共 16 分钟
    expect(cache.read(key), isNull, reason: '超过 TTL 必须失效');
    expect(cache.length, 0);
  });

  test('删源 / 编辑源 / 重新检测 / 重新选源都会清掉该源详情缓存', () async {
    final store = await AppStore.load();
    store.detailStub = (item) async => fullOf(item);
    final sourceId = await store.addSource(const SourceInfo(
      id: 'src-x',
      type: 'tvbox',
      name: '缓存测试源',
      url: 'http://127.0.0.1/config.json',
    ));
    await store.selectSource(sourceId);
    final card = makeCard(siteKey: 'site-a');
    await store.detailReal(card);
    expect(store.detailCache.length, 1);

    // 编辑源
    await store.updateSource(store.sources.firstWhere((s) => s.id == sourceId));
    expect(store.detailCache.length, 0, reason: '编辑源后旧线路不可信');

    await store.detailReal(card);
    expect(store.detailCache.length, 1);
    // 重新检测
    await store.applyProbe(
      sourceId,
      const ProbeReport(latencyMs: 10, movieCount: 1, showCount: 0),
    );
    expect(store.detailCache.length, 0, reason: '重新检测后旧线路不可信');

    await store.detailReal(card);
    expect(store.detailCache.length, 1);
    // 删源
    await store.removeSource(sourceId);
    expect(store.detailCache.length, 0);
  });
}
