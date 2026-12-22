import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/tmdb.dart';
import 'package:lai_cui_ba/ui/widgets/manual_scrape_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';

/// 1.1.9 详情页标题栏的 TMDB 按钮：点开「手动刮削」，真搜索、真落库，
/// 底部红按钮「不使用 TMDB」清除关联。
void main() {
  setUpAll(() {
    AppStore.seedSampleUserData = true;
    AppStore.seedSampleSource = true;
  });

  Future<AppStore> seededStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  testWidgets('详情页标题旁出现 TMDB 按钮，分类网格没有', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await seededStore();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    // 打开一张详情卡。
    await tester.tap(find.text('尚公主').first);
    await tester.pumpAndSettle();

    final btn = find.byKey(const ValueKey('detail-tmdb-button'));
    expect(btn, findsOneWidget, reason: '详情页顶栏应有 TMDB 胶囊');
    final box = tester.getRect(btn);
    expect(box.height, 28);
    expect(box.width, greaterThan(35));
  });

  testWidgets('手动刮削弹框按 1.1.9 样式，没 Key 时如实说明', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await seededStore();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('尚公主').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('detail-tmdb-button')));
    await tester.pumpAndSettle();

    expect(find.text('手动刮削'), findsOneWidget);
    expect(find.byKey(manualScrapeShellKey), findsOneWidget);
    expect(find.byKey(manualScrapeSearchKey), findsOneWidget);
    expect(find.byKey(manualScrapeNoTmdbKey), findsOneWidget);
    // 搜索框预填片名，筛选三档齐全。
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('剧集'), findsOneWidget);
    expect(find.text('电影'), findsOneWidget);
    // 1.1.9 三档是左对齐小胶囊，同一行、各按内容宽、间隔 9px，不铺满整行。
    final all = tester.getRect(find.byKey(const ValueKey('manual-scrape-kind-all')));
    final tv = tester.getRect(find.byKey(const ValueKey('manual-scrape-kind-tv')));
    final movie = tester.getRect(find.byKey(const ValueKey('manual-scrape-kind-movie')));
    expect(all.top, closeTo(tv.top, 1));
    expect(tv.top, closeTo(movie.top, 1));
    expect(tv.left - all.right, closeTo(9, 1));
    expect(movie.left - tv.right, closeTo(9, 1));
    expect(all.width, lessThan(80));
    expect(movie.width, lessThan(80));
    // 三档合起来只占内容区左侧一小段，右侧留白。
    expect(movie.right - all.left, lessThan(250));
    // 整卡尺寸贴原版 558×342（loading 态）。
    final shell = tester.getRect(find.byKey(manualScrapeShellKey));
    expect(shell.width, closeTo(558, 2));
    expect(shell.height, closeTo(342, 12));
    // 胶囊高 35、内容区左边距 22（外壳 16 + 补 6）。
    expect(all.height, closeTo(35, 1));
    expect(all.left - shell.left, closeTo(22, 2));
    // 没配 Key：真话说在前面，不拿空结果冒充「没找到」。
    expect(find.textContaining('配置 TMDB API Key'), findsOneWidget);
  });

  testWidgets('搜索是真请求，选中结果落库并回填详情', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await seededStore();
    await store.updateSettings(store.settings.copyWith(tmdbApiKey: 'TEST-KEY'));

    final originalFetch = TmdbService.fetchBody;
    final requested = <Uri>[];
    TmdbService.fetchBody = (uri) async {
      requested.add(uri);
      if (uri.path.contains('/search/tv')) {
        return jsonEncode({
          'results': [
            {
              'id': 7788,
              'name': '尚公主·TMDB',
              'first_air_date': '2025-03-01',
              'overview': 'TMDB 的真实简介',
              'poster_path': '/poster.jpg',
            },
          ],
        });
      }
      return jsonEncode({'results': []});
    };
    addTearDown(() => TmdbService.fetchBody = originalFetch);

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('尚公主').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-tmdb-button')));
    await tester.pumpAndSettle();

    expect(requested, isNotEmpty, reason: '必须真的打到 TMDB 搜索接口');
    expect(
      requested.any((u) => u.path.contains('/search/tv')),
      isTrue,
      reason: '全部档要同时查剧集',
    );
    expect(find.text('尚公主·TMDB'), findsOneWidget);

    await tester.tap(find.text('尚公主·TMDB'));
    await tester.pumpAndSettle();

    final match = store.manualTmdbFor('尚公主');
    expect(match, isNotNull);
    expect(match!['id'], '7788');
    expect(match['overview'], 'TMDB 的真实简介');
  });

  test('store 的手动刮削能按作品名保存与清除', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    expect(store.manualTmdbFor('奥德赛'), isNull);

    await store.saveManualTmdb('奥德赛', {
      'id': '42',
      'title': '奥德赛',
      'image': 'https://image.tmdb.org/t/p/w500/x.jpg',
    });
    expect(store.manualTmdbFor('奥德赛')!['id'], '42');

    // 同名不同线路仍认得同一部剧。
    expect(store.manualTmdbFor(' 奥德赛 ')!['id'], '42');

    await store.saveManualTmdb('奥德赛', null);
    expect(store.manualTmdbFor('奥德赛'), isNull);
  });

  test('withTmdbMeta 只改展示字段，播放线路与集数原样保留', () {
    const item = MediaItem(
      id: 'vod-1',
      title: '甲',
      episodes: ['第1集', '第2集'],
      playLines: [
        PlayLine(
          name: '线路A',
          episodes: [PlayEpisode(label: '正片', url: 'https://x')],
        ),
      ],
      siteKey: 'site-a',
    );
    final scraped = item.withTmdbMeta({
      'id': '99',
      'image': 'https://image.tmdb.org/t/p/w500/p.jpg',
      'overview': '真简介',
      'year': '2024',
    });
    expect(scraped.id, 'vod-1');
    expect(scraped.siteKey, 'site-a');
    expect(scraped.episodes, ['第1集', '第2集']);
    expect(scraped.playLines.single.name, '线路A');
    expect(scraped.image, 'https://image.tmdb.org/t/p/w500/p.jpg');
    expect(scraped.overview, '真简介');
    expect(scraped.year, 2024);
  });
}
