import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/common_pages.dart';
import 'package:lai_cui_ba/ui/pages/follow_calendar_page.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('收藏搜索开关只在打开时保留查询词', () async {
    final store = await AppStore.load();
    expect(store.favoritesSearchOpen, isFalse);
    store.toggleFavoritesSearch();
    store.setFavoritesQuery('尚公主');
    expect(store.favoritesSearchOpen, isTrue);
    expect(store.favoritesQuery, '尚公主');
    store.toggleFavoritesSearch();
    expect(store.favoritesSearchOpen, isFalse);
    expect(store.favoritesQuery, '');
  });

  testWidgets('收藏搜索开启后搜索框和胶囊都有合适顶部留白', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await store.toggleFavorite(const FavoriteEntry(
      key: 'src|nodejs_jianpian|9',
      sourceId: 'src',
      title: '测试收藏影片',
      poster: '',
      siteKey: 'nodejs_jianpian',
      vodId: '9',
      latest: '共 2 集',
    ));
    store.toggleFavoritesSearch();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: const Scaffold(body: FavoritesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final searchPad = tester.widget<Padding>(
      find.byKey(const ValueKey('favorites-search-pad')),
    );
    final chipsPad = tester.widget<Padding>(
      find.byKey(const ValueKey('favorites-chips-pad')),
    );
    // 搜索框与胶囊统一 12px 顶部留白。
    expect((searchPad.padding as EdgeInsets).top, 12);
    expect((chipsPad.padding as EdgeInsets).top, 12);
  });

  testWidgets('收藏未开搜索时胶囊顶部也是 12px，开关切换间距不跳', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await store.toggleFavorite(const FavoriteEntry(
      key: 'src|nodejs_jianpian|9',
      sourceId: 'src',
      title: '测试收藏影片',
      poster: '',
      siteKey: 'nodejs_jianpian',
      vodId: '9',
      latest: '共 2 集',
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: const Scaffold(body: FavoritesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      (tester.widget<Padding>(
        find.byKey(const ValueKey('favorites-chips-pad')),
      ).padding as EdgeInsets).top,
      12,
    );
    expect(find.byKey(const ValueKey('favorites-search-pad')), findsNothing);
  });

  testWidgets('追剧页未登录时如实空态并指向账号管理', (tester) async {
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: const Scaffold(body: FollowCalendarPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有登录 Trakt 或 Bangumi'), findsOneWidget);
    expect(find.textContaining('设置 → 账号管理'), findsOneWidget);
    expect(find.text('去登录'), findsOneWidget);
  });
}
