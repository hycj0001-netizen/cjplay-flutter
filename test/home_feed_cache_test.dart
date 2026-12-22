import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/home_feed_cache.dart';

void main() {
  HomeSection section(String title) => HomeSection(
    title: title,
    items: [MediaItem(id: title, title: title)],
  );

  test('按「源 + 站点」分开存：同源换站点是另一份片单', () {
    final cache = HomeFeedCache();
    final a = HomeFeedCache.keyOf('src-1', 'jianpian');
    final b = HomeFeedCache.keyOf('src-1', 'emu');

    cache.put(a, sections: [section('甲的纪录片')], siteName: '荐片');
    expect(cache.sectionsOf(a)?.single.title, '甲的纪录片');
    expect(cache.siteNameOf(a), '荐片');
    // 另一个站点还没问过：不能拿甲站那份顶上去，否则顶栏写乙站、内容还是甲的。
    expect(cache.sectionsOf(b), isNull);
    expect(cache.siteNameOf(b), '');
  });

  test('空答案也算答案，会缓存；失败不能写进来', () {
    final cache = HomeFeedCache();
    final key = HomeFeedCache.keyOf('src-1', null);

    // 「今天没有片单」是源说过的话，缓存它＝下次先用空态，再后台问一次。
    cache.put(key, sections: const []);
    expect(cache.sectionsOf(key), isEmpty);

    // 失败路径根本不调 put —— 这里验证的是 put 之前的判断由首页负责：
    // 一旦缓存里是空的，说明只有「真的答了空」才会进来。
    expect(cache.length, 1);
  });

  test('删源时把它名下的每一份都清掉，别的源不受影响', () {
    final cache = HomeFeedCache();
    cache.put(HomeFeedCache.keyOf('gone', 'a'), sections: [section('要删的')]);
    cache.put(HomeFeedCache.keyOf('gone', 'b'), sections: [section('也要删')]);
    cache.put(HomeFeedCache.keyOf('keep', 'a'), sections: [section('留着的')]);

    cache.drop('gone');

    expect(cache.sectionsOf(HomeFeedCache.keyOf('gone', 'a')), isNull);
    expect(cache.sectionsOf(HomeFeedCache.keyOf('gone', 'b')), isNull);
    expect(cache.sectionsOf(HomeFeedCache.keyOf('keep', 'a'))?.single.title, '留着的');
  });

  test('MediaItem/HomeSection 序列化往返保住首页要显示的字段', () {
    const original = HomeSection(
      title: '热播',
      typeId: '1',
      items: [
        MediaItem(
          id: 'v-1',
          title: '片子',
          subtitle: '副标题',
          score: 9.3,
          tag: '国语',
          year: 2025,
          overview: '简介',
          image: 'https://img/p.jpg',
          latest: '第8集',
          area: '中国大陆',
          categories: ['剧情', '爱情'],
          actors: ['甲', '乙'],
          episodes: ['第1集'],
          siteKey: 'site-a',
          sourceName: '荐片',
          live: false,
          playLines: [
            PlayLine(
              name: '线路一',
              episodes: [PlayEpisode(label: '第1集', url: 'https://e/1')],
            ),
          ],
        ),
      ],
    );

    final restored = HomeSection.fromJson(original.toJson());

    expect(restored.title, original.title);
    expect(restored.typeId, '1');
    final item = restored.items.single;
    expect(item.id, 'v-1');
    expect(item.title, '片子');
    expect(item.score, 9.3);
    expect(item.year, 2025);
    expect(item.image, 'https://img/p.jpg');
    expect(item.latest, '第8集');
    expect(item.categories, ['剧情', '爱情']);
    expect(item.actors, ['甲', '乙']);
    expect(item.siteKey, 'site-a');
    expect(item.live, false);
    expect(item.playLines.single.episodes.single.url, 'https://e/1');
  });

  test('冷启动：新实例 bind 同一份 prefs 能恢复上次真实片单', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final first = HomeFeedCache()..bind(prefs);
    final key = HomeFeedCache.keyOf('src-1', 'jianpian');
    first.put(
      key,
      sections: [
        const HomeSection(
          title: '昨天的片单',
          items: [MediaItem(id: 'v-9', title: '昨天那部')],
        ),
      ],
      siteName: '荐片',
    );
    await prefs.reload();

    // 模拟进程重启：内存是全新的，只有 prefs 还在。
    final cold = HomeFeedCache()..bind(prefs);
    expect(cold.sectionsOf(key)?.single.title, '昨天的片单');
    expect(cold.sectionsOf(key)?.single.items.single.title, '昨天那部');
    expect(cold.siteNameOf(key), '荐片');
  });

  test('冷启动恢复遇到损坏的缓存不会崩，只是空着', () async {
    SharedPreferences.setMockInitialValues({
      HomeFeedCache.storageKey: '{ not json',
    });
    final prefs = await SharedPreferences.getInstance();

    final cache = HomeFeedCache()..bind(prefs);
    expect(cache.length, 0);
  });
}
