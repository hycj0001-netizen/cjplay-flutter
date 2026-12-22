import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';

/// 1.1.9 的选集筛选按钮不靠选中底色表达状态：
/// - 「原集名」切到原集名后文字变「整理后」，方便切回去；
/// - 「正序」切成「倒序」，同时分页标签从 1-20 / 21-40 变成 40-21 / 20-1。
void main() {
  setUp(() => LcbColors.applyTheme());
  tearDown(() => LcbColors.applyTheme());

  Future<void> pumpDetail(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: DetailPage(
            item: MediaItem(
              id: 'detail-filter-toggle',
              title: '尚公主',
              posterSeed: 1,
              episodes: List.generate(40, (i) => '第${i + 1}集'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Color chipFill(WidgetTester tester, String label) {
    final container = find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration,
      ),
    ).first;
    return (tester.widget<Container>(container).decoration! as BoxDecoration)
        .color!;
  }

  testWidgets('两个筛选按钮只换文字不换底色，倒序翻转分页标签', (tester) async {
    await pumpDetail(tester);

    for (final label in ['原集名', '正序']) {
      final text = find.text(label);
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style?.fontWeight, FontWeight.w600,
          reason: '$label 应加粗');
    }
    expect(find.text('1-20'), findsOneWidget);
    expect(find.text('21-40'), findsOneWidget);
    final nameFill = chipFill(tester, '原集名');
    final sortFill = chipFill(tester, '正序');
    expect(nameFill, LcbColors.searchFill);
    expect(sortFill, LcbColors.searchFill);

    await tester.tap(find.text('原集名'));
    await tester.pump();
    expect(find.text('原集名'), findsNothing);
    expect(find.text('整理后'), findsOneWidget);
    expect(chipFill(tester, '整理后'), nameFill);

    await tester.tap(find.text('正序'));
    await tester.pump();
    expect(find.text('正序'), findsNothing);
    expect(find.text('倒序'), findsOneWidget);
    expect(chipFill(tester, '倒序'), sortFill);

    for (final label in ['整理后', '倒序', '定位', '共 40 集']) {
      final text = find.text(label);
      expect(text, findsOneWidget, reason: '$label 应出现在选集工具栏');
      final style = tester.widget<Text>(text).style!;
      expect(style.fontWeight, FontWeight.w600, reason: '$label 应加粗');
    }
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final value = text.data ?? '';
      if (value.contains('荐片') || value.contains('线路')) {
        expect(text.style?.fontWeight, FontWeight.w600,
            reason: '$value 应加粗');
      }
    }

    expect(find.text('1-20'), findsNothing);
    expect(find.text('21-40'), findsNothing);
    expect(find.text('40-21'), findsOneWidget);
    expect(find.text('20-1'), findsOneWidget);
    expect(
      tester.getRect(find.text('40-21')).left,
      lessThan(tester.getRect(find.text('20-1')).left),
      reason: '倒序后第一页应显示 40-21，而不是把每页标签倒着写',
    );
  });
}
