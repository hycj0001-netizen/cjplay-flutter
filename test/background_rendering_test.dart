import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/background_images.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/background_image.dart';

/// 渲染链验证：背景图片写入配置后，shell 的主区域与侧边栏都出现
/// LcbBackgroundImage 层；默认未设置时两层存在但不渲染图片（SizedBox 空层）。
void main() {
  Future<AppStore> pumpApp(WidgetTester tester, {BackgroundConfig? config}) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    if (config != null) {
      await store.updateBackgroundConfig(config);
    }
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    return store;
  }

  testWidgets('默认无背景：主区域与侧边栏各有一个空背景层', (tester) async {
    await pumpApp(tester);
    final layers = find.byType(LcbBackgroundImage);
    expect(layers, findsNWidgets(2));
    for (final widget in layers.evaluate()) {
      final w = widget.widget as LcbBackgroundImage;
      expect(w.slot, anyOf('main', 'sidebar'));
      expect(w.config.hasMain, isFalse);
      expect(w.config.hasSidebar, isFalse);
    }
  });

  testWidgets('设置两张背景：主区域与侧边栏层各自读到对应配置', (tester) async {
    // 只验证配置传递：不写真实图片文件（Image.file 解码在 widget test 里需
    // runAsync，会拖住），LcbBackgroundImage 遇文件不存在返回空层，配置仍可读。
    await pumpApp(
      tester,
      config: const BackgroundConfig(
        mainFile: 'main.png',
        sidebarFile: 'sidebar.jpg',
        blur: 6,
      ),
    );

    final layers = find.byType(LcbBackgroundImage).evaluate();
    expect(layers.length, 2);
    final main = layers
        .map((e) => e.widget as LcbBackgroundImage)
        .firstWhere((w) => w.slot == 'main');
    final sidebar = layers
        .map((e) => e.widget as LcbBackgroundImage)
        .firstWhere((w) => w.slot == 'sidebar');
    expect(main.config.mainFile, 'main.png');
    expect(sidebar.config.sidebarFile, 'sidebar.jpg');
    expect(sidebar.config.blur, 6);
  });

  testWidgets('设置页自定义背景子页显示真实入口而非占位', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('自定义背景'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义背景').last);
    await tester.pumpAndSettle();

    expect(find.text('选择背景图片'), findsOneWidget);
    expect(find.text('选择侧边栏背景'), findsOneWidget);
    expect(find.textContaining('遮挡'), findsWidgets);
    expect(find.textContaining('模糊'), findsWidgets);
  });

  testWidgets('选图后子页显示更换/已设置，清除行出现', (tester) async {
    final store = await pumpApp(
      tester,
      config: const BackgroundConfig(mainFile: 'main.png'),
    );
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('自定义背景'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义背景').last);
    await tester.pumpAndSettle();

    expect(find.text('更换背景图片'), findsOneWidget);
    expect(find.text('已设置'), findsOneWidget);
    expect(find.text('清除背景'), findsOneWidget);
    // 未设置的侧边栏仍显示选择入口。
    expect(find.text('选择侧边栏背景'), findsOneWidget);

    await tester.tap(find.text('清除背景'));
    await tester.pumpAndSettle();
    expect(store.backgroundConfig.hasMain, isFalse);
    expect(find.text('选择背景图片'), findsOneWidget);
  });
}
