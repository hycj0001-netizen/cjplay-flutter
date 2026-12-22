import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/settings_page.dart' show accentSwatchKey;
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';

/// 真实交互链：设置 → 外观 → 强调色 → 点色板，必须落盘并由 main.dart 重建
/// 主题；点默认项恢复内置紫。色板弹框仍走 LcbDialogShell 基线。
void main() {
  setUp(() => LcbColors.applyAccent(0));
  tearDown(() => LcbColors.applyAccent(0));

  Future<AppStore> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    return store;
  }

  Future<void> openAccent(WidgetTester tester) async {
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('强调色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('强调色'));
    await tester.pumpAndSettle();
  }

  testWidgets('点选色板持久化并即时变色，弹框走统一外壳', (tester) async {
    final store = await pumpApp(tester);
    await openAccent(tester);

    expect(find.byType(LcbDialogShell), findsOneWidget);
    // 第一个色板是 #FF2D55（与设置页 _accentPalette 顺序一致）。
    const red = Color(0xFFFF2D55);
    expect(find.byKey(accentSwatchKey(red.toARGB32())), findsOneWidget);
    expect(find.byKey(accentSwatchKey(0)), findsOneWidget);
    await tester.tap(find.byKey(accentSwatchKey(red.toARGB32())));
    await tester.pumpAndSettle();

    expect(store.settings.customAccent, red.toARGB32());
    expect(LcbColors.primary, red);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.colorScheme.primary, red);

    // 重启后仍是选中的强调色。
    final reloaded = await AppStore.load();
    expect(reloaded.settings.customAccent, red.toARGB32());
  });

  testWidgets('点默认项恢复内置紫', (tester) async {
    final store = await pumpApp(tester);
    await store.updateSettings(
      store.settings.copyWith(
        accent: '#ff2d55',
        customAccent: const Color(0xFFFF2D55).toARGB32(),
      ),
    );
    await tester.pumpAndSettle();

    await openAccent(tester);
    final builtin = find.byKey(accentSwatchKey(0));
    expect(builtin, findsOneWidget);
    await tester.tap(builtin);
    await tester.pumpAndSettle();

    expect(store.settings.customAccent, 0);
    expect(LcbColors.primary, LcbColors.primaryBuiltin);
  });
}
