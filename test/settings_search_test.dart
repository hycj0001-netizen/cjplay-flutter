import 'dart:ui' show Size;

import 'package:flutter/material.dart'
    show BoxDecoration, Color, Container, Text;
import 'package:flutter/widgets.dart'
    show Scrollable, ScrollableState, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/settings_search_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('SettingsSearchEntry matches title, subtitle and breadcrumb', () {
    const entry = SettingsSearchEntry(
      title: '源图标包',
      subtitle: '导入并管理图标',
      path: '设置 › 数据与存储 › 数据',
      subPage: '数据与存储',
    );
    expect(entry.matches(''), isTrue);
    expect(entry.matches('源'), isTrue); // title
    expect(entry.matches('图标'), isTrue); // subtitle
    expect(entry.matches('数据'), isTrue); // breadcrumb
    expect(entry.matches('DATA'), isFalse); // no match, case-insensitive only
    expect(entry.matches('播放'), isFalse);
  });

  testWidgets('settings magnifier opens 搜索设置, filters and jumps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();

    // The title-adjacent magnifier must open the settings search, not the
    // global movie search. A stale onOpenSearch binding fails here: the
    // movie-search screen has no 搜索设置 title field.
    expect(find.byKey(const ValueKey('settings-search-trigger')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-search-trigger')));
    await tester.pumpAndSettle();

    expect(find.text('搜索设置'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-search-field')), findsOneWidget);
    // 1.1.9: empty query shows only the centered hint, not the whole index.
    expect(find.byKey(const ValueKey('settings-search-hint')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-search-count')), findsNothing);
    expect(find.byKey(const ValueKey('settings-search-result-外观')), findsNothing);

    // Typing a query narrows the live result count and rows.
    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      '外观',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-search-count')), findsOneWidget);
    final countText = tester
        .widget<Text>(find.byKey(const ValueKey('settings-search-count')))
        .data!;
    expect(countText, matches(RegExp(r'^\d+ 个结果$')));
    expect(
      find.byKey(const ValueKey('settings-search-result-外观')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-search-result-播放')),
      findsNothing,
    );

    // Tapping a result returns to settings and lands on the owning sub-page.
    await tester.tap(find.byKey(const ValueKey('settings-search-result-外观')));
    await tester.pumpAndSettle();
    expect(find.text('搜索设置'), findsNothing);
    expect(find.text('外观').last, findsOneWidget);
  });

  testWidgets('searching 源 returns real multi-page results with breadcrumbs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-search-trigger')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      '源',
    );
    await tester.pumpAndSettle();

    final countText = tester
        .widget<Text>(find.byKey(const ValueKey('settings-search-count')))
        .data!;
    final count = int.parse(countText.split(' ').first);
    // The original shows 47 results; our index is built from the real rows we
    // actually ship, so the exact number differs, but a single-character query
    // must span multiple sub-pages and show breadcrumb text.
    expect(count, greaterThan(3), reason: '源 should span several settings');

    // At least one result exposes a 设置 › breadcrumb (the original shows the
    // owning path on every result row).
    expect(find.textContaining('设置 › '), findsWidgets);
  });

  testWidgets('the clear button resets the query back to the hint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-search-trigger')));
    await tester.pumpAndSettle();

    final field = find.byKey(const ValueKey('settings-search-field'));
    await tester.enterText(field, '一个不存在的设置项zzzz');
    await tester.pumpAndSettle();
    expect(find.text('0 个结果'), findsOneWidget);

    expect(find.byKey(const ValueKey('settings-search-clear')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-search-clear')));
    await tester.pumpAndSettle();
    expect(find.text('0 个结果'), findsNothing);
    expect(find.byKey(const ValueKey('settings-search-count')), findsNothing);
    expect(find.byKey(const ValueKey('settings-search-hint')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-search-result-外观')), findsNothing);
  });

  testWidgets('picking a sub-page result opens it and scrolls the row into view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-search-trigger')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      '预载时长上限',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('settings-search-result-预载时长上限')),
    );
    // Let the jump build and the scroll finish; keep pumping until the row's
    // accent flash shows up, then confirm it fades back out.
    final targetRow = find.text('预载时长上限');
    final expectedFill = Color.alphaBlend(
      LcbColors.primaryDim.withValues(alpha: 0.24),
      LcbColors.card,
    );
    bool hasFlash() => tester
        .widgetList<Container>(
          find.ancestor(of: targetRow, matching: find.byType(Container)),
        )
        .any((c) {
          final d = c.decoration;
          return d is BoxDecoration && d.color == expectedFill;
        });
    var flashed = false;
    for (var i = 0; i < 60 && !flashed; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      flashed = hasFlash();
    }
    expect(
      flashed,
      isTrue,
      reason: 'the jumped-to row must flash with the accent highlight',
    );

    await tester.pumpAndSettle();
    expect(
      hasFlash(),
      isFalse,
      reason: 'the flash must fade back to the normal row fill',
    );
    expect(find.text('搜索设置'), findsNothing);
    // The owning 播放 sub-page scrolled so the matched row is on screen.
    final row = find.text('预载时长上限');
    expect(row, findsOneWidget);
    final rect = tester.getRect(row);
    expect(rect.top, greaterThanOrEqualTo(60));
    expect(rect.bottom, lessThanOrEqualTo(800));
    final lists = tester.stateList<ScrollableState>(find.byType(Scrollable));
    expect(
      lists.any((state) => state.position.pixels > 0),
      isTrue,
      reason: 'the target row lives below the fold and must be scrolled to',
    );
  });
}
