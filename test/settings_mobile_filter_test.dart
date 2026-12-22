import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart';

/// 手机端（Android / iOS）不该出现只对桌面有意义的设置：侧边栏背景、
/// 键盘快捷键、系统环境代理、原生窗口直出，以及桌面/电视专属的播放按钮。
void main() {
  Future<void> pumpMobileSettings(WidgetTester tester) async {
    debugMobilePlatformOverride = true;
    addTearDown(() => debugMobilePlatformOverride = null);
    UiLocale.debugReset();

    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
  }

  Future<void> openRow(WidgetTester tester, String title) async {
    final row = find.text(title).first;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
  }

  testWidgets('手机端隐藏桌面专属设置项', (tester) async {
    await pumpMobileSettings(tester);

    await openRow(tester, '外观');
    expect(find.text('自定义背景'), findsNothing);
    expect(find.text('字体与字号'), findsOneWidget);
    await back(tester);

    await openRow(tester, '播放');
    expect(find.text('老板键'), findsNothing);
    expect(find.text('摸鱼小窗快捷键'), findsNothing);
    expect(find.text('视频走系统代理'), findsNothing);
    expect(find.text('后台播放'), findsOneWidget);

    await openRow(tester, '内核设置');
    expect(find.text('MPV'), findsWidgets);
    expect(find.text('画面直出'), findsNothing);
    expect(find.text('硬解兼容模式'), findsOneWidget);
    await back(tester);

    await openRow(tester, '播放页按钮布局');
    expect(find.text('全屏'), findsOneWidget);
    expect(find.text('画中画'), findsOneWidget);
    expect(find.text('AirPlay（iOS）'), findsNothing);
    await back(tester);
    await back(tester);

    await openRow(tester, '搜索与输入');
    expect(find.text('平台列表布局'), findsNothing);
    expect(find.text('聚合搜索'), findsOneWidget);
  });
}
