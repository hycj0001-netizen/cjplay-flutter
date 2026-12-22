import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

/// 强调色真实接入：色板随 AppSettings.customAccent 变化，整棵 widget 树即时
/// 变色，默认（0）精确回到内置紫，设置改动持久化到 shared_preferences。
void main() {
  setUp(() => LcbColors.applyAccent(0));
  tearDown(() => LcbColors.applyAccent(0));

  test('默认强调色精确等于内置紫，零回归', () {
    LcbColors.applyAccent(0);
    expect(LcbColors.primary, LcbColors.primaryBuiltin);
    expect(LcbColors.primaryDim, LcbColors.primaryDimBuiltin);
    expect(LcbColors.primaryContainer, LcbColors.primaryContainerBuiltin);
  });

  test('选中色板后主色/次级色/容器色整套派生', () {
    const red = Color(0xFFFF2D55);
    LcbColors.applyAccent(red.toARGB32());
    expect(LcbColors.primary, red);
    // 次级色是主色向灰的插值，不等于主色也不等于内置紫。
    expect(LcbColors.primaryDim, isNot(red));
    expect(LcbColors.primaryDim, isNot(LcbColors.primaryDimBuiltin));
    // 容器色是主色向白的浅色插值。
    expect(LcbColors.primaryContainer, isNot(LcbColors.primaryContainerBuiltin));
    expect(LcbColors.onPrimaryContainer, LcbColors.primaryDim);
  });

  test('切回 0 恢复内置紫', () {
    LcbColors.applyAccent(const Color(0xFF007AFF).toARGB32());
    expect(LcbColors.primary, isNot(LcbColors.primaryBuiltin));
    LcbColors.applyAccent(0);
    expect(LcbColors.primary, LcbColors.primaryBuiltin);
  });

  test('buildBclTheme 用 accent 生成 ColorScheme', () {
    const blue = Color(0xFF007AFF);
    final base = buildBclTheme();
    final themed = buildBclTheme(accent: blue.toARGB32());
    expect(base.colorScheme.primary, LcbColors.primaryBuiltin);
    expect(themed.colorScheme.primary, blue);
    expect(themed.colorScheme.primaryContainer, LcbColors.primaryContainer);
  });

  testWidgets('设置改动后运行中的 app 主题即时变色', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump();

    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app().theme!.colorScheme.primary, LcbColors.primaryBuiltin);

    const green = Color(0xFF34C759);
    await store.updateSettings(
      store.settings.copyWith(
        accent: 'green',
        customAccent: green.toARGB32(),
      ),
    );
    await tester.pump();
    expect(app().theme!.colorScheme.primary, green);
    // 直接读 token 的 widget 也跟着变。
    expect(LcbColors.primary, green);
  });

  test('customAccent 随 AppSettings 往返持久化', () async {
    SharedPreferences.setMockInitialValues({});
    final color = const Color(0xFFAF52DE).toARGB32();
    final store = await AppStore.load();
    await store.updateSettings(
      store.settings.copyWith(accent: 'purple', customAccent: color),
    );
    final reloaded = await AppStore.load();
    expect(reloaded.settings.customAccent, color);
    expect(reloaded.settings.accent, 'purple');
  });

  test('AppSettings 默认强调色字段', () {
    const settings = AppSettings();
    expect(settings.accent, '自定义');
    expect(settings.customAccent, 0);
  });
}
