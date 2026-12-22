import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/detail_nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/follow_client.dart';
import 'package:lai_cui_ba/services/short_drama_follow.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/follow_calendar_page.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppStore> loggedInStore() async {
    final store = await AppStore.load();
    await store.saveFollowAccount(const FollowAccount(
      platform: FollowPlatform.trakt,
      accessToken: 'TOKEN',
      username: 'lcb',
    ));
    return store;
  }

  testWidgets('已登录时拉取并展示真实日历更新', (tester) async {
    final store = await loggedInStore();
    var fetched = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: FollowCalendarPage(
              clientFactory: (account) => FollowClient(
                platform: account.platform,
                token: account.accessToken,
                requestBody: (uri, method, headers, body) async {
                  fetched++;
                  return '[{"air_date":"2026-12-04","show":{"title":"某剧","ids":{"trakt":42}},'
                      '"episode":{"season":2,"number":5,"title":"第五集"}}]';
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(fetched, 1);
    expect(find.text('某剧'), findsOneWidget);
    expect(find.textContaining('S2E5'), findsOneWidget);
    expect(find.textContaining('追更中'), findsOneWidget);
  });

  testWidgets('已登录但没有更新时如实空态', (tester) async {
    final store = await loggedInStore();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: FollowCalendarPage(
              clientFactory: (account) => FollowClient(
                platform: account.platform,
                token: account.accessToken,
                requestBody: (uri, method, headers, body) async => '[]',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('没有追更的剧集更新'), findsOneWidget);
  });

  testWidgets('没登录账号也能看短剧追更，检查走真实详情并清红点', (tester) async {
    final store = await AppStore.load();
    await store.addShortDramaFollow(const ShortDramaFollow(
      key: 'short-drama|site-a|vod-1',
      title: '短剧一',
      siteKey: 'site-a',
      vodId: 'vod-1',
      episode: 3,
      hasUpdate: true,
    ));
    store.detailStub = (item) async => MediaItem(
          id: item.id,
          title: item.title,
          siteKey: item.siteKey,
          episodes: const ['第1集', '第2集', '第3集', '第4集', '第5集'],
        );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: const FollowCalendarPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.pumpAndSettle(); // 进入后的已读是异步落盘

    expect(find.text('短剧追更  1 部'), findsOneWidget);
    expect(find.textContaining('已记录 3 集'), findsOneWidget);
    // 1.1.9「进入后自动已读」：进追剧页就清红点，不等检查。
    expect(store.hasUnreadShortDramaUpdate, isFalse);

    await tester.tap(find.text('立即检查短剧更新'));
    await tester.pumpAndSettle();

    expect(store.shortDramaFollows.single.episode, 5);
    expect(find.textContaining('已更新，共 5 集'), findsOneWidget);
    expect(find.textContaining('发现 1 部短剧有更新'), findsOneWidget);
  });

  testWidgets('追剧页内容与历史/收藏共用同一条左边距（桌面 40）', (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await store.addShortDramaFollow(const ShortDramaFollow(
      key: 'short-drama|site-a|vod-1',
      title: '短剧一',
      siteKey: 'site-a',
      vodId: 'vod-1',
      episode: 3,
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: const FollowCalendarPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1.1.9: same 40px gutter as 历史/收藏, not the old hardcoded 24.
    expect(tester.getTopLeft(find.text('短剧追更  1 部')).dx, 40);
  });

  testWidgets('点短剧条目把加入时的站点与资源 id 交回原详情页', (tester) async {
    final store = await AppStore.load();
    await store.addShortDramaFollow(const ShortDramaFollow(
      key: 'short-drama|site-b|vod-42',
      title: '回源短剧',
      siteKey: 'site-b',
      vodId: 'vod-42',
      sourceName: '某资源',
      episode: 8,
    ));
    MediaItem? opened;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: LcbDetailScope(
              open: (item, {episodeIndex}) => opened = item,
              child: const FollowCalendarPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('回源短剧'));
    await tester.pumpAndSettle();

    expect(opened, isNotNull);
    expect(opened!.id, 'vod-42');
    expect(opened!.siteKey, 'site-b');
    expect(opened!.sourceName, '某资源');
  });

  testWidgets('进入后已读保留更新文案与最后更新时间', (tester) async {
    final store = await AppStore.load();
    await store.addShortDramaFollow(ShortDramaFollow(
      key: 'short-drama|site-a|vod-1',
      title: '短剧一',
      siteKey: 'site-a',
      vodId: 'vod-1',
      episode: 20,
      hasUpdate: true,
      updateKind: 'episode',
      lastFoundAt: DateTime(2026, 12, 3, 9, 7).millisecondsSinceEpoch,
    ));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: const FollowCalendarPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(store.hasUnreadShortDramaUpdate, isFalse);
    expect(find.textContaining('已更新，共 20 集'), findsOneWidget);
    expect(find.textContaining('最后更新：12-03 09:07'), findsOneWidget);
  });
}
