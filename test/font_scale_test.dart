import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 「字体与字号」：缩放整个 textTheme，并在设置改动后立即应用到运行中的 app。
void main() {
  test('theme scales every text style, default unchanged', () {
    final base = buildBclTheme();
    final big = buildBclTheme(fontScale: 1.2);
    expect(base.textTheme.titleLarge!.fontSize, 18);
    expect(big.textTheme.titleLarge!.fontSize, closeTo(21.6, 0.001));
    expect(big.textTheme.bodySmall!.fontSize, closeTo(14.4, 0.001));
  });

  testWidgets('changing the setting updates the app theme live', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump();

    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app().theme!.textTheme.titleLarge!.fontSize, 18);

    await store.updateSettings(store.settings.copyWith(fontScale: 1.2));
    await tester.pump();
    expect(app().theme!.textTheme.titleLarge!.fontSize, closeTo(21.6, 0.001));
  });
}
