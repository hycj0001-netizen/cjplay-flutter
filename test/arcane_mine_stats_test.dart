import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/watch_activity_store.dart';

Finder _mineScrollable() => find
    .descendant(
      of: find.byKey(const ValueKey('arcane-mine-list')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _pumpMine(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.byKey(const ValueKey('shell-nav-item-mine')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WatchActivityStore.instance.resetForTests();
  });

  tearDown(() async {
    await WatchActivityStore.instance.flush();
    await WatchActivityStore.instance.resetForTests();
  });

  testWidgets('我的页观看概览：显示真实总时长、类型分布与刷剧排行', (tester) async {
    final watch = WatchActivityStore.instance;
    await watch.record(
      seconds: 7200,
      title: '热播电影',
      now: DateTime(2026, 12, 22, 20),
    );
    await watch.record(
      seconds: 3600,
      title: '追更长剧',
      isSeries: true,
      episodeKey: '0',
      now: DateTime(2026, 12, 23, 21),
    );
    await watch.record(
      seconds: 1800,
      title: '配角电影',
      now: DateTime(2026, 12, 24, 10),
    );
    await watch.flush();
    await _pumpMine(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('arcane-mine-stats')),
      200,
      scrollable: _mineScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-stats')), findsOneWidget);
    expect(find.text('观看概览'), findsOneWidget);
    expect(find.text('类型分布'), findsOneWidget);
    expect(find.text('刷剧排行'), findsOneWidget);
    expect(find.text('3 天有观看'), findsOneWidget);
    expect(find.text('热播电影'), findsOneWidget);
    expect(find.text('追更长剧'), findsOneWidget);
    expect(find.text('配角电影'), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-top-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-top-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-top-3')), findsOneWidget);
    // 排行第一是累计 2 小时的电影，第二是 1 小时的剧集。
    final top1 = tester.getTopLeft(
      find.byKey(const ValueKey('arcane-mine-top-1')),
    );
    final top2 = tester.getTopLeft(
      find.byKey(const ValueKey('arcane-mine-top-2')),
    );
    expect(top2.dy, greaterThan(top1.dy));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('arcane-mine-top-1')),
        matching: find.text('热播电影'),
      ),
      findsOneWidget,
    );
    expect(find.text('2.00 小时'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('管理显示内容：观看统计可隐藏并恢复，偏好写入本机', (tester) async {
    await WatchActivityStore.instance.record(
      seconds: 600,
      title: '测试电影',
      now: DateTime(2026, 12, 24, 10),
    );
    await WatchActivityStore.instance.flush();
    await _pumpMine(tester);
    final manage = find.byKey(const ValueKey('arcane-mine-manage'));
    await tester.ensureVisible(manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('arcane-mine-toggle-stats'));
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-stats')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('flutter.arcaneMineHiddenModules'),
      contains('stats'),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('arcane-mine-stats')),
      200,
      scrollable: _mineScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-stats')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页题材分布：有题材时按题材列出真实时长', (tester) async {
    final watch = WatchActivityStore.instance;
    await watch.record(
      seconds: 3600,
      title: '悬疑电影',
      categories: const ['悬疑', '犯罪'],
      now: DateTime(2026, 12, 24, 20),
    );
    await watch.record(
      seconds: 1800,
      title: '爱情剧',
      isSeries: true,
      episodeKey: '0',
      categories: const ['爱情'],
      now: DateTime(2026, 12, 24, 21),
    );
    await watch.flush();
    await _pumpMine(tester);
    final stats = find.byKey(const ValueKey('arcane-mine-stats'));
    await tester.scrollUntilVisible(
      stats,
      200,
      scrollable: _mineScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('按作品题材累计观看时长'), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-category-悬疑')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-category-犯罪')), findsOneWidget);
    expect(find.byKey(const ValueKey('arcane-mine-category-爱情')), findsOneWidget);
    expect(find.text('悬疑'), findsOneWidget);
    expect(find.text('爱情'), findsOneWidget);
    // 1 小时与 30 分钟的时长文本各出现（题材行 + 概览）。
    expect(find.text('1.00 小时'), findsWidgets);
    expect(find.text('30 分钟'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页题材分布：没有题材数据时不显示题材行，只给说明', (tester) async {
    final watch = WatchActivityStore.instance;
    await watch.record(
      seconds: 600,
      title: '没题材的片子',
      now: DateTime(2026, 12, 24, 22),
    );
    await watch.flush();
    await _pumpMine(tester);
    final stats = find.byKey(const ValueKey('arcane-mine-stats'));
    await tester.scrollUntilVisible(
      stats,
      200,
      scrollable: _mineScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('按累计观看时长'), findsOneWidget);
    expect(find.text('按作品题材累计观看时长'), findsNothing);
    expect(find.byKey(const ValueKey('arcane-mine-category-未分类')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
