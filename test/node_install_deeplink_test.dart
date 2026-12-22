import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/nav.dart';
import 'package:lai_cui_ba/main.dart' show LcbApp;
import 'package:lai_cui_ba/models/models.dart' show LcbPage;
import 'package:lai_cui_ba/services/node_channel.dart' show nodeMissingNotice;
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/home_page.dart';

void main() {
  testWidgets('首页 Node 安装按钮直接带目标子页跳设置，不再停在设置根列表', (
    tester,
  ) async {
    LcbPage? opened;
    String? capturedSub;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LcbNavScope(
            openPage: (page, {String? settingsSub}) {
              opened = page;
              capturedSub = settingsSub;
            },
            child: Builder(
              builder: (context) => HomeNotice(
                icon: CupertinoIcons.exclamationmark_triangle,
                title: '猫源还不能工作',
                subtitle: nodeMissingNotice,
                hint: '到「设置 → 第三方环境插件配置 → Node.js 运行环境」安装一次，猫源就能用了。',
                onInstallNode: () => LcbNavScope.openOf(
                  context,
                  LcbPage.settings,
                  settingsSub: lcbThirdPartyEnvSub,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('去安装 Node.js'));
    await tester.pumpAndSettle();

    expect(opened, LcbPage.settings);
    expect(capturedSub, lcbThirdPartyEnvSub);
    // No extra confirmation: the button already says 去安装 Node.js.
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('深链直接挂到第三方环境插件配置子页，返回箭头仍回设置根列表', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.spider = null;
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    // Call through the same scope the real home notice uses, so this covers
    // the shell's hand-off as well as the settings page's initial sub-page.
    LcbNavScope.openOf(
      tester.element(find.text('设置').first),
      LcbPage.settings,
      settingsSub: lcbThirdPartyEnvSub,
    );
    await tester.pumpAndSettle();

    expect(find.text(lcbThirdPartyEnvSub), findsOneWidget);
    // 桌面子页是 TVBox 兼容环境入口卡，带一句插件说明。
    expect(find.text('TVBox 兼容环境'), findsOneWidget);
    expect(find.text('jar / JS 站点与扫码登录，环境插件单独安装'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    // 回到根列表：这行只在设置根列表出现，子页没有。
    expect(find.text('猫源配置与网盘登录'), findsOneWidget);
    expect(find.text('jar / JS 站点与扫码登录，环境插件单独安装'), findsNothing);
  });
}
