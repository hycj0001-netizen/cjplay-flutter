import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/watch_activity_store.dart';

Future<AppStore> _pumpMine(WidgetTester tester, {Size? size}) async {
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

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WatchActivityStore.instance.resetForTests();
  });

  tearDown(() async {
    await WatchActivityStore.instance.flush();
    await WatchActivityStore.instance.resetForTests();
  });

  testWidgets('观看日历：打开月历、切换月份、点选过去日期并回今天', (tester) async {
    await _pumpMine(tester);
    final now = DateTime.now();
    await tester.tap(find.byKey(const ValueKey('arcane-mine-calendar')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-mine-month-calendar')),
      findsOneWidget,
    );
    expect(
      find.text('${now.year}年${now.month}月'),
      findsOneWidget,
    );
    // 切到上个月再切回来。
    await tester.tap(find.byKey(const ValueKey('arcane-calendar-prev')));
    await tester.pumpAndSettle();
    final prev = DateTime(now.year, now.month - 1, 1);
    expect(find.text('${prev.year}年${prev.month}月'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('arcane-calendar-next')));
    await tester.pumpAndSettle();
    expect(find.text('${now.year}年${now.month}月'), findsOneWidget);

    // 选本月一个不等于今天的日期，卡片标题变成日期且月历收起。
    final targetDay = now.day == 1 ? 2 : 1;
    await tester.tap(
      find.byKey(
        ValueKey('arcane-calendar-day-${now.year}-${now.month}-$targetDay'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-mine-month-calendar')),
      findsNothing,
    );
    expect(find.text('${now.month}月$targetDay日'), findsOneWidget);

    // 再开日历点「今天」恢复今天。
    await tester.tap(find.byKey(const ValueKey('arcane-mine-calendar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arcane-calendar-today')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-month-calendar')), findsNothing);
    expect(find.text('今天'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('管理显示内容：可隐藏并恢复活动卡片与最近观看，偏好写入本机', (tester) async {
    await _pumpMine(tester);
    expect(find.byKey(const ValueKey('arcane-mine-cards')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('arcane-mine-all-history')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('arcane-mine-manage')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-mine-toggle-activity')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('arcane-mine-toggle-quick')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('arcane-mine-toggle-recent')),
      findsOneWidget,
    );

    // 隐藏活动卡片：卡片消失，管理按钮仍可恢复。
    await tester.tap(find.byKey(const ValueKey('arcane-mine-toggle-activity')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-cards')), findsNothing);
    expect(find.byKey(const ValueKey('arcane-mine-manage')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('arcane-mine-toggle-activity')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-cards')), findsOneWidget);

    // 隐藏最近观看区：其“全部”入口消失、开关偏好写入本机。
    await tester.tap(find.byKey(const ValueKey('arcane-mine-toggle-recent')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-mine-all-history')),
      findsNothing,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('flutter.arcaneMineHiddenModules'),
      contains('recent'),
    );
    await tester.tap(find.byKey(const ValueKey('arcane-mine-manage')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 宽小屏打开月历与管理面板不溢出', (tester) async {
    await _pumpMine(tester, size: const Size(320, 640));
    await tester.tap(find.byKey(const ValueKey('arcane-mine-calendar')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('arcane-mine-month-calendar')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('arcane-mine-calendar')));
    await tester.pumpAndSettle();
    final manage = find.byKey(const ValueKey('arcane-mine-manage'));
    await tester.ensureVisible(manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arcane-mine-toggle-recent')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
