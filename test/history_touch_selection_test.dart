import 'dart:ui' show Size;

import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

HistoryEntry _entry(String key, String title) => HistoryEntry(
      key: key,
      sourceId: 'src',
      title: title,
      poster: '',
      episode: '第1集',
      episodeIndex: 0,
      positionMs: 1000,
      durationMs: 10000,
      updatedAt: 0,
      siteKey: 'site',
      vodId: key,
    );

Future<AppStore> _storeWithHistory() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.putHistory(_entry('src|site|1', '测试影片甲'));
  await store.putHistory(_entry('src|site|2', '测试影片乙'));
  return store;
}

Future<void> _openHistory(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(411, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('我的').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('历史').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('long-pressing a history row enters selection and picks it', (
    tester,
  ) async {
    final store = await _storeWithHistory();
    await _openHistory(tester, store);

    expect(find.text('已选 1'), findsNothing);
    await tester.longPress(find.text('测试影片甲'));
    await tester.pumpAndSettle();

    expect(store.historySelecting, isTrue);
    expect(store.selectedHistoryKeys, {'src|site|1'});
    expect(find.text('已选 1'), findsOneWidget);

    // Once in selection mode a normal tap toggles another row, and no longer
    // opens the detail page.
    await tester.tap(find.text('测试影片乙'));
    await tester.pumpAndSettle();
    expect(store.selectedHistoryKeys, {'src|site|1', 'src|site|2'});
    expect(find.text('已选 2'), findsOneWidget);
  });

  testWidgets('long press enters selection and header 完成 exits it', (
    tester,
  ) async {
    final store = await _storeWithHistory();
    await _openHistory(tester, store);

    // 1.1.9 历史页头只有网格/清空，没有独立多选按钮；触屏靠长按进批量态。
    await tester.longPress(find.text('测试影片甲'));
    await tester.pumpAndSettle();

    expect(store.historySelecting, isTrue);
    expect(store.selectedHistoryKeys, {'src|site|1'});
    expect(find.text('已选 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('history-done-button')));
    await tester.pumpAndSettle();
    expect(store.historySelecting, isFalse);
    expect(find.text('已选 1'), findsNothing);
  });
}
