import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/core/search_state.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/spider_session.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/search_page.dart';

/// 平台列表布局：顶部横排（默认）严格一行，按可用宽度决定显示几个站点，
/// 其余收进「还有 N 个站点」；单列则全部列出。
void main() {
  group('fitSiteChipsInRow', () {
    // 每个 chip 宽 100，「全部」也 100；尾标固定 80。间距 9。
    List<double> widths(int sites) => [for (var i = 0; i <= sites; i++) 100.0];
    double tail(int hidden) => 80.0 + hidden; // 隐藏越多字越宽，验证自洽

    test('宽屏放得下全部时不折叠', () {
      final shown = fitSiteChipsInRow(
        maxWidth: 100 + 9 * 10 + 100 * 10,
        chipWidths: widths(10),
        siteCount: 10,
        tailWidth: tail,
      );
      expect(shown, 10);
    });

    test('窄屏显示更少站点，且连尾标一起算进宽度', () {
      // 全部100 + 2个站点(100*2) + 间距9*3 + 尾标(80+8)=415 刚好
      final shown = fitSiteChipsInRow(
        maxWidth: 415,
        chipWidths: widths(10),
        siteCount: 10,
        tailWidth: tail,
      );
      expect(shown, 2);
      // 再窄一点只剩 1 个：100 + 109 + 9 + tail(9)=89 = 307
      expect(
        fitSiteChipsInRow(
          maxWidth: 307,
          chipWidths: widths(10),
          siteCount: 10,
          tailWidth: tail,
        ),
        1,
      );
    });

    test('可用宽度随隐藏数变化时仍自洽', () {
      // shown=7, hidden=3 需要 100 + 7*109 + 9 + tail(83)=955 > 855，
      // 所以退到 shown=6（100 + 6*109 + 9 + tail(84)=847）。
      final shown = fitSiteChipsInRow(
        maxWidth: 855,
        chipWidths: widths(10),
        siteCount: 10,
        tailWidth: tail,
      );
      expect(shown, 6);
    });
  });

  Future<AppStore> storeWithLayout(String layout) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.updateSettings(
      store.settings.copyWith(platformListLayout: layout),
    );
    return store;
  }

  LcbSearch tenSites() {
    final search = LcbSearch(
      sitesProvider: (_) => const [],
      realSearchStream: (keyword, {strict = false}) async* {
        for (var i = 0; i < 10; i++) {
          yield SpiderSearchSite(
            site: '站点$i',
            items: [MediaItem(id: '$i', title: '片$i')],
          );
        }
      },
      canReachSource: () => true,
    );
    search.setQuery('测试');
    search.submit();
    return search;
  }

  LcbSearch manySites(int count) {
    final search = LcbSearch(
      sitesProvider: (_) => const [],
      realSearchStream: (keyword, {strict = false}) async* {
        for (var i = 0; i < count; i++) {
          yield SpiderSearchSite(
            site: '站点$i',
            items: [MediaItem(id: '$i', title: '片$i')],
          );
        }
      },
      canReachSource: () => true,
    );
    search.setQuery('测试');
    search.submit();
    return search;
  }

  Widget host(AppStore store, LcbSearch search) => StoreScope(
    store: store,
    child: LcbSearchScope(
      search: search,
      child: const MaterialApp(home: Scaffold(body: SearchPage())),
    ),
  );

  testWidgets('折叠态严格一行，超出宽度的站点收进尾标', (tester) async {
    final store = await storeWithLayout('preset2');
    await tester.pumpWidget(host(store, tenSites()));
    await tester.pumpAndSettle();

    // 默认视口放不下 10 个站点：一定有尾标，最后一个站点不可见。
    expect(find.textContaining('还有 '), findsOneWidget);
    expect(find.text('站点9'), findsNothing);
    expect(find.byType(Wrap), findsNothing, reason: '折叠态不折行');
  });

  Future<int> pumpChipsAt(WidgetTester tester, Size size, AppStore store, LcbSearch search) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(store, search));
    await tester.pumpAndSettle();
    final chips = List.generate(
      10,
      (i) => find.byKey(ValueKey('site-chip-站点$i')),
    ).where((f) => f.evaluate().isNotEmpty).toList();
    if (chips.isEmpty) return 0;
    final firstDy = tester.getTopLeft(chips.first).dy;
    for (final chip in chips.skip(1)) {
      expect(
        tester.getTopLeft(chip).dy,
        closeTo(firstDy, 1),
        reason: '所有可见站点必须在同一行',
      );
    }
    expect(find.byType(Wrap), findsNothing, reason: '折叠态不折行');
    return chips.length;
  }

  testWidgets('宽屏折叠态一行显示更多站点', (tester) async {
    final store = await storeWithLayout('preset2');
    final wide = await pumpChipsAt(
      tester,
      const Size(1500, 1040),
      store,
      tenSites(),
    );
    expect(wide, greaterThan(0));
  });

  testWidgets('窄屏折叠态仍是一行，但显示更少站点', (tester) async {
    final store = await storeWithLayout('preset2');
    final narrow = await pumpChipsAt(
      tester,
      const Size(360, 800),
      store,
      tenSites(),
    );
    final wide = await pumpChipsAt(
      tester,
      const Size(1500, 1040),
      store,
      tenSites(),
    );
    expect(wide, greaterThan(narrow), reason: '宽 $wide / 窄 $narrow');
  });

  testWidgets('single lists every site without folding', (tester) async {
    final store = await storeWithLayout('single');
    await tester.pumpWidget(host(store, tenSites()));
    await tester.pumpAndSettle();

    expect(find.text('还有 2 个站点'), findsNothing);
    expect(find.text('站点9'), findsOneWidget);
  });

  testWidgets('手机端忽略左侧竖排，始终顶部横排严格一行', (tester) async {
    debugMobilePlatformOverride = true;
    addTearDown(() => debugMobilePlatformOverride = null);

    // 即便历史设置里存的是左侧竖排，手机上也没有侧栏可放，必须回到
    // 顶部横排 + 按宽度折叠，否则 chip 会拉成一整列。
    final store = await storeWithLayout('single');
    await tester.pumpWidget(host(store, tenSites()));
    await tester.pumpAndSettle();

    expect(find.byType(Wrap), findsNothing, reason: '折叠态不折行');
    expect(find.textContaining('还有 '), findsOneWidget);
    expect(find.text('站点9'), findsNothing);
  });

  testWidgets('截图场景：18 个站点在桌面宽度下折叠态仍严格一行，展开后换行', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1240, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await storeWithLayout('preset2');
    final search = manySites(18);
    await tester.pumpWidget(host(store, search));
    await tester.pumpAndSettle();

    // 折叠态：有尾标、不折行、所有可见 chip 同一 y。
    expect(find.textContaining('还有 '), findsOneWidget);
    expect(find.byType(Wrap), findsNothing);
    final folded = List.generate(
      18,
      (i) => find.byKey(ValueKey('site-chip-站点$i')),
    ).where((f) => f.evaluate().isNotEmpty).toList();
    expect(folded, isNotEmpty);
    final dy = tester.getTopLeft(folded.first).dy;
    for (final chip in folded) {
      expect(tester.getTopLeft(chip).dy, closeTo(dy, 1));
    }
    expect(folded.length, lessThan(18), reason: '放不下全部，才有尾标');

    // 点展开：全部 18 个站点都出现，并用 Wrap 换行。
    await tester.tap(find.byKey(const ValueKey('site-expand-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(Wrap), findsOneWidget);
    expect(
      find.byKey(const ValueKey('site-chip-站点17')),
      findsOneWidget,
      reason: '展开后最后一个站点也可见',
    );
  });

  group('站点 chip 过滤空结果', () {
    Widget hostWithGroups(AppStore store, List<SpiderSearchSite> groups) {
      final search = LcbSearch(
        sitesProvider: (_) => const [],
        realSearchStream: (keyword, {strict = false}) async* {
          for (final group in groups) {
            yield group;
          }
        },
        canReachSource: () => true,
      );
      search.setQuery('测试');
      search.submit();
      return StoreScope(
        store: store,
        child: LcbSearchScope(
          search: search,
          child: const MaterialApp(home: Scaffold(body: SearchPage())),
        ),
      );
    }

    testWidgets('无结果的站点不生成 chip，有结果的站点保留', (tester) async {
      final store = await storeWithLayout('preset2');
      await tester.pumpWidget(
        hostWithGroups(store, const [
          SpiderSearchSite(site: '空站点甲', items: []),
          SpiderSearchSite(
            site: '有结果',
            items: [MediaItem(id: '1', title: '片1')],
          ),
          SpiderSearchSite(site: '空站点乙', items: []),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('site-chip-有结果')), findsOneWidget);
      expect(find.byKey(const ValueKey('site-chip-空站点甲')), findsNothing);
      expect(find.byKey(const ValueKey('site-chip-空站点乙')), findsNothing);
    });

    testWidgets('全部空结果时走无结果空态，不显示任何站点 chip', (tester) async {
      final store = await storeWithLayout('preset2');
      await tester.pumpWidget(
        hostWithGroups(store, const [
          SpiderSearchSite(site: '空站点甲', items: []),
          SpiderSearchSite(site: '空站点乙', items: []),
        ]),
      );
      await tester.pumpAndSettle();

      // 全部站点都空 → outcome.isEmpty → 走「没有找到相关影视」空态，
      // 整个 chip 行都不渲染，自然不会出现「站点 0」。
      expect(find.text('没有找到相关影视'), findsOneWidget);
      expect(find.textContaining('空站点'), findsNothing);
      expect(find.byKey(const ValueKey('site-expand-toggle')), findsNothing);
    });
  });
}
