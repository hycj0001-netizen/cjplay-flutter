import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart';

/// 外观模式：浅色 / 深色 / 自动三态真实接入。默认浅色与既有像素对齐逐字节
/// 一致；深色是标准深色语义（原版有 ThemeMode 但无深色截图可取，属超越项）。
void main() {
  setUp(() => LcbColors.applyTheme());
  tearDown(() => LcbColors.applyTheme());

  test('默认浅色与内置色板逐字节一致，零回归', () {
    LcbColors.applyTheme();
    expect(LcbColors.page, lightPalette.page);
    expect(LcbColors.surface, lightPalette.surface);
    expect(LcbColors.text, lightPalette.text);
    expect(LcbColors.primary, LcbColors.primaryBuiltin);
    expect(LcbColors.isDark, false);
  });

  test('resolvedBrightness 解析 浅/深/跟随系统', () {
    expect(resolvedBrightness('light', Brightness.dark), Brightness.light);
    expect(resolvedBrightness('dark', Brightness.light), Brightness.dark);
    expect(resolvedBrightness('system', Brightness.dark), Brightness.dark);
    expect(resolvedBrightness('system', Brightness.light), Brightness.light);
    expect(resolvedBrightness('weird', Brightness.dark), Brightness.dark);
  });

  test('深色色板：surface 深、text 浅、卡片比页面亮一级', () {
    LcbColors.applyTheme(themeMode: 'dark');
    expect(LcbColors.isDark, true);
    expect(LcbColors.surface.computeLuminance(), lessThan(0.1));
    expect(LcbColors.page.computeLuminance(),
        lessThanOrEqualTo(LcbColors.surface.computeLuminance()));
    expect(LcbColors.text.computeLuminance(), greaterThan(0.7));
    expect(LcbColors.card.computeLuminance(),
        greaterThan(LcbColors.surface.computeLuminance()));
  });

  test('buildBclTheme 按 themeMode 生成亮/暗 ThemeData', () {
    final light = buildBclTheme(themeMode: 'light', platformBrightness: Brightness.dark);
    final dark = buildBclTheme(themeMode: 'dark', platformBrightness: Brightness.light);
    final auto = buildBclTheme(themeMode: 'system', platformBrightness: Brightness.dark);

    expect(light.brightness, Brightness.light);
    expect(light.scaffoldBackgroundColor, lightPalette.page);
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, darkPalette.page);
    expect(dark.textTheme.bodyLarge!.color, darkPalette.text);
    expect(auto.brightness, Brightness.dark);
    expect(auto.scaffoldBackgroundColor, darkPalette.page);
  });

  test('深色叠加强调色仍在深色色板内派生', () {
    const blue = Color(0xFF007AFF);
    LcbColors.applyTheme(themeMode: 'dark', accent: blue.toARGB32());
    expect(LcbColors.primary, blue);
    expect(LcbColors.isDark, true);
    expect(LcbColors.primaryContainer, isNot(lightPalette.primaryContainer));
  });

  testWidgets('设置 themeMode=dark 后运行中 app 即时变深色', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump();

    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app().theme!.brightness, Brightness.light);

    await store.updateSettings(store.settings.copyWith(themeMode: 'dark'));
    await tester.pump();
    expect(app().theme!.brightness, Brightness.dark);
    expect(app().theme!.scaffoldBackgroundColor, darkPalette.page);
    expect(LcbColors.isDark, true);
  });

  testWidgets('自动模式注入深色平台亮度时 app 用深色', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.updateSettings(store.settings.copyWith(themeMode: 'system'));
    await tester.pumpWidget(LcbApp(
      store: store,
      platformBrightness: Brightness.dark,
    ));
    await tester.pump();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.brightness, Brightness.dark);
    expect(app.theme!.scaffoldBackgroundColor, darkPalette.page);
  });

  testWidgets('外观模式弹框写入 themeMode 并打勾', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    expect(find.text('自动'), findsWidgets);

    await tester.tap(find.text('外观模式').first);
    await tester.pumpAndSettle();
    expect(find.byKey(LcbChoiceDialog.shellKey), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(LcbChoiceDialog.optionsKey),
        matching: find.text('深色'),
      ),
    );
    await tester.pumpAndSettle();

    expect(store.settings.themeMode, 'dark');
    final reloaded = await AppStore.load();
    expect(reloaded.settings.themeMode, 'dark');
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.brightness, Brightness.dark);
  });

  test('themeMode 随 AppSettings 往返持久化', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await store.updateSettings(store.settings.copyWith(themeMode: 'dark'));
    final reloaded = await AppStore.load();
    expect(reloaded.settings.themeMode, 'dark');
    expect(const AppSettings().themeMode, 'system');
  });
}
