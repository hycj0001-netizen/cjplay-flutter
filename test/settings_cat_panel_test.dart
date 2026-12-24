import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart'
    show LcbDialogShell;

void main() {
  setUpAll(() => AppStore.seedSampleSource = true);
  tearDownAll(() => AppStore.seedSampleSource = false);

  testWidgets('电脑端点猫源配置项直接弹选源框，没有中间子页', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.spider = null;
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    // Desktop-only: the row is present and tapping it opens the picker right
    // away -- there is no 猫源配置网页 intermediate sub page any more.
    await tester.scrollUntilVisible(
      find.text('猫源配置与网盘登录'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('猫源配置与网盘登录'), findsOneWidget);
    await tester.tap(find.text('猫源配置与网盘登录').first);
    await tester.pumpAndSettle();

    expect(find.text('猫源配置网页'), findsNothing);
    expect(
      find.text('选择猫源，在浏览器中登录网盘或调整站点配置。登录由源自行保存。'),
      findsOneWidget,
    );
    expect(find.text('示例源'), findsOneWidget);

    await tester.tap(find.text('示例源'));
    await tester.pumpAndSettle();

    expect(find.descendant(
      of: find.byType(LcbDialogShell),
      matching: find.text('猫源配置网页'),
    ), findsOneWidget);
    expect(find.text('没有可用的猫源运行环境，无法打开配置网页。'), findsOneWidget);
    expect(find.text('知道了'), findsOneWidget);
    // No WebView/blank page fallback: the honest reason is the only result.
    expect(find.text('打不开猫源配置网页'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('猫源配置与网盘登录只在电脑端展示，手机端隐藏', (tester) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Force the mobile layout; the platform gate is the same one the row uses.
    debugMobilePlatformOverride = true;
    addTearDown(() => debugMobilePlatformOverride = null);

    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    // On a phone the shell uses bottom nav instead of the desktop sidebar, so
    // drill in through the settings entry that exists in that layout.
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(find.text('猫源配置与网盘登录'), findsNothing);
  });
}
