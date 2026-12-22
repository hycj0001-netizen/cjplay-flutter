import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  setUpAll(() => AppStore.seedSampleSource = true);
  tearDownAll(() => AppStore.seedSampleSource = false);

  testWidgets('资源页多选底栏钉在窗口底部，不随卡片增减上移', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('资源').last);
    await tester.pumpAndSettle();

    // 对勾圆圈进入多选。
    await tester.tap(find.byIcon(CupertinoIcons.checkmark_circle).first);
    await tester.pumpAndSettle();

    final bar = find.byKey(const ValueKey('resource-select-footer'));
    expect(bar, findsOneWidget);

    // 1.1.9 底栏：#F6F6F8 圆角条，高 50，底部留 8px，贴窗口底边。
    final before = tester.getRect(bar);
    expect(before.height, closeTo(50, 1));
    expect(before.bottom, closeTo(1040 - 8, 1));
    final container = tester.widget<Container>(bar);
    expect(
      (container.decoration! as BoxDecoration).color,
      const Color(0xFFF6F6F8),
    );

    // 勾选卡片后，底栏位置不能因为内容变化而上移。
    final firstId = store.sources.first.id;
    await tester.tap(find.byKey(ValueKey('resource-card-$firstId')));
    await tester.pumpAndSettle();
    expect(tester.getRect(bar), before);
    expect(find.text('已选 1 个'), findsOneWidget);
  });
}
