import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart' show FollowEntry, FollowPlatform;
import 'package:lai_cui_ba/services/download_manager.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/watch_activity_store.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WatchActivityStore.instance.resetForTests();
    await DownloadManager.instance.resetForTests();
  });

  tearDown(() async {
    await WatchActivityStore.instance.flush();
    await WatchActivityStore.instance.resetForTests();
    await DownloadManager.instance.resetForTests();
  });

  Future<AppStore> pumpPhone(WidgetTester tester, {Size? size}) async {
    tester.view.physicalSize = size ?? const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-mine')));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('手机我的页：安卓原版观看活动布局且真实显示统计', (tester) async {
    await pumpPhone(tester);
    expect(find.byKey(const ValueKey('arcane-mine-list')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-updates')), findsOneWidget);
    expect(find.text('暂无更新'), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-cards')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-activity-today')), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('0.00'), findsWidgets);
    expect(find.text('小时'), findsWidgets);
    expect(find.text('部电影'), findsWidgets);
    expect(find.text('集剧'), findsWidgets);
    expect(find.text('00:00'), findsWidgets);
    expect(find.text('24:00'), findsWidgets);
    expect(find.byKey(const ValueKey('arcane-mine-calendar')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 记录 72 秒后今天卡片应变为 0.02 小时；最近7天也包含这 72 秒。
    final now = DateTime.now();
    await WatchActivityStore.instance.record(
      seconds: 72,
      title: '观看测试片',
      now: DateTime(now.year, now.month, now.day, now.hour),
    );
    await WatchActivityStore.instance.flush();
    await tester.pump();
    expect(find.text('0.02'), findsWidgets);
    // 最近观看操作可切到历史页并返回。
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('arcane-mine-all-history')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-mine-all-history')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-panel-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('arcane-mine-panel-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-list')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机我的页窄屏不溢出，日期条与入口可点', (tester) async {
    await pumpPhone(tester, size: const Size(320, 700));
    expect(tester.takeException(), isNull);
    final today = DateTime.now();
    final cell = find.byKey(
      ValueKey('arcane-day-${today.month}-${today.day}'),
    );
    expect(cell, findsOneWidget);
    await tester.tap(cell);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('arcane-mine-chip-我的收藏')),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-mine-chip-我的收藏')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-panel-back')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页缓存入口打开缓存页空态，底栏可返回我的页', (tester) async {
    await pumpPhone(tester);
    final chip = find.byKey(const ValueKey('arcane-mine-chip-缓存'));
    await tester.scrollUntilVisible(
      chip,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(chip, findsOneWidget);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-cache-list')), findsOneWidget);
    expect(find.text('还没有缓存的剧集'), findsOneWidget);
    expect(find.text('仅 WiFi 下载'), findsOneWidget);
    // 壳层缓存页由页头显示“缓存”，不重复页内大标题。
    expect(find.byKey(const ValueKey('arcane-cache-title')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-mine')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-list')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页管理显示内容：可关掉更新提示与观看日历，并写进偏好', (tester) async {
    await pumpPhone(tester);
    expect(find.byKey(const ValueKey('arcane-mine-updates')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-calendar')), findsOneWidget);

    final manage = find.byKey(const ValueKey('arcane-mine-manage'));
    await tester.tap(manage);
    await tester.pumpAndSettle();

    final calendarChip = find.byKey(
      const ValueKey('arcane-mine-toggle-calendar'),
    );
    final updatesChip = find.byKey(
      const ValueKey('arcane-mine-toggle-updates'),
    );
    expect(calendarChip, findsOneWidget);
    expect(updatesChip, findsOneWidget);

    // 关掉更新提示：那一行消失。
    await tester.tap(updatesChip);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-updates')), findsNothing);

    // 关掉观看日历：日历按钮与展开面板一起收起。
    await tester.tap(calendarChip);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-calendar')), findsNothing);

    // 选择写进偏好：hidden 列表里带上这两个 id。
    final prefs = await SharedPreferences.getInstance();
    final hidden = prefs.getString('flutter.arcaneMineHiddenModules') ?? '';
    expect(hidden.contains('calendar'), isTrue);
    expect(hidden.contains('updates'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页追剧排行：没有追剧时如实写空态', (tester) async {
    await pumpPhone(tester);
    // 统计卡在页面下半部，ListView 懒构建：先滚到「追剧排行」再断言。
    await tester.scrollUntilVisible(
      find.text('追剧排行'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-mine-follow-empty')),
      findsOneWidget,
    );
    expect(find.text('还没有追剧，详情页点「追剧」加入'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页追剧排行：按加入时间新到旧取前三，显示平台标签', (tester) async {
    // 三部追剧，加入时间递增；排行应按新到旧 = 丙、乙、甲。
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.addFollow(
      const FollowEntry(
        key: 'follow-trakt-1',
        title: '甲剧',
        platform: FollowPlatform.trakt,
        externalId: '1',
        addedAt: 1000,
      ),
    );
    await store.addFollow(
      const FollowEntry(
        key: 'follow-bangumi-2',
        title: '乙剧',
        platform: FollowPlatform.bangumi,
        externalId: '2',
        addedAt: 2000,
      ),
    );
    await store.addFollow(
      const FollowEntry(
        key: 'follow-trakt-3',
        title: '丙剧',
        platform: FollowPlatform.trakt,
        externalId: '3',
        addedAt: 3000,
      ),
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-mine')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('追剧排行'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('追剧排行'), findsOneWidget);
    expect(find.text('按加入时间 · 前 3 名'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('arcane-mine-follow-empty')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('arcane-mine-follow-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-follow-3')), findsOneWidget);
    expect(find.text('丙剧'), findsOneWidget);
    expect(find.text('乙剧'), findsOneWidget);
    expect(find.text('甲剧'), findsOneWidget);
    // 平台标签用原名。
    expect(find.text('Bangumi'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
