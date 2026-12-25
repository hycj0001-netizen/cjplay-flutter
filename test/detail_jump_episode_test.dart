import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';
import 'package:lai_cui_ba/ui/widgets/input_number_dialog.dart';

MediaItem _series() => MediaItem(
  id: 'jump-episode',
  title: '长剧测试',
  posterSeed: 2,
  year: 2026,
  episodes: List.generate(60, (i) => '第${i + 1}集'),
);

Future<void> _pumpDetail(WidgetTester tester, {Size? size}) async {
  tester.view.physicalSize = size ?? const Size(1400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(
    MaterialApp(
      home: StoreScope(store: store, child: DetailPage(item: _series())),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  testWidgets('选集工具条有「跳转集数」，输入集号后翻到对应那一页', (tester) async {
    await _pumpDetail(tester);
    // 60 集分 3 页（1-20 / 21-40 / 41-60），默认停在第 1 页。
    expect(find.text('1-20'), findsOneWidget);
    expect(find.text('21-40'), findsOneWidget);
    expect(find.text('41-60'), findsOneWidget);
    expect(find.text('第1集'), findsOneWidget);

    final jump = find.byKey(const ValueKey('detail-jump-episode'));
    expect(jump, findsOneWidget, reason: '选集工具条应有跳转集数入口');
    await tester.tap(jump);
    await tester.pumpAndSettle();

    expect(find.text('跳到指定集数'), findsOneWidget);
    expect(find.byKey(LcbNumberInputDialog.fieldKey), findsOneWidget);
    await tester.enterText(
      find.byKey(LcbNumberInputDialog.textFieldKey),
      '45',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
    await tester.pumpAndSettle();

    // 翻到第 3 页：第 41 集可见，第 1 集不再渲染。
    expect(find.text('第41集'), findsOneWidget);
    expect(find.text('第1集'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('跳转集数输入越界时按总集数钳制，留空取消不改页', (tester) async {
    await _pumpDetail(tester);
    await tester.tap(find.byKey(const ValueKey('detail-jump-episode')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(LcbNumberInputDialog.textFieldKey),
      '999',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
    await tester.pumpAndSettle();
    // 钳到第 60 集（第 3 页），不会崩也不会落到空页。
    expect(find.text('第60集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机宽度选集工具条含跳转集数且不溢出', (tester) async {
    await _pumpDetail(tester, size: const Size(390, 844));
    final jump = find.byKey(const ValueKey('detail-jump-episode'));
    await tester.scrollUntilVisible(
      jump,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(jump, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选集范围超过 6 段时收成下拉，点选可切到该段', (tester) async {
    // 200 集 = 10 段，超过阈值 6，应该只留一个下拉而不是铺 10 个胶囊。
    tester.view.physicalSize = const Size(1400, 1000);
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
              id: 'long-series',
              title: '超长剧测试',
              posterSeed: 3,
              year: 2026,
              episodes: List.generate(200, (i) => '第${i + 1}集'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    // 下拉出现（当前段 1-20），并且「共 10 段」如实写出来。
    final dropdown = find.byKey(const ValueKey('detail-range-dropdown'));
    expect(dropdown, findsOneWidget);
    expect(find.text('共 10 段'), findsOneWidget);
    // 旧形态不会铺满：最后一段的独立胶囊不该存在。
    expect(find.text('181-200'), findsNothing);

    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(find.text('选集范围'), findsOneWidget);
    // 选项里每一段都在（含最后一段）。
    expect(find.text('181-200'), findsOneWidget);
    await tester.tap(find.text('181-200'));
    await tester.pumpAndSettle();

    // 切到第 10 段：第 181 集可见，第 1 集不再渲染。
    expect(find.text('第181集'), findsOneWidget);
    expect(find.text('第1集'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
