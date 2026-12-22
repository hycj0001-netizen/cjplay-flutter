import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/node_channel.dart' show NodeChannel;
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart';

/// The Android Node.js install rows live in the 第三方环境插件配置 sub page.
/// 猫源配置与网盘登录 is desktop-only and opens a picker with no sub page, so
/// on Android it must be hidden and the install row must be on the other page.
void main() {
  Future<void> pumpAndroidSettings(WidgetTester tester) async {
    debugPlatformOverride = LcbPlatform.android;
    addTearDown(() => debugPlatformOverride = null);
    UiLocale.debugReset();

    // The real Node channel is unavailable on the desktop test host; answer
    // state() with an installed runtime so the section renders its rows.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NodeChannel.channel, (call) async {
      if (call.method == 'state') {
        return <String, dynamic>{
          'installed': true,
          'abi': 'arm64-v8a',
          'supported': true,
          'version': '18.20.4',
          'size': 62475584,
          'running': false,
          'error': null,
        };
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(NodeChannel.channel, null));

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

  testWidgets('Android 下猫源配置项隐藏，Node 安装行在第三方环境插件配置子页', (
    tester,
  ) async {
    await pumpAndroidSettings(tester);

    // 猫源配置与网盘登录 is desktop-only: no row, hence no sub page at all.
    expect(find.text('猫源配置与网盘登录'), findsNothing);

    await openRow(tester, '第三方环境插件配置');
    // 手机端原生支持 TVBox，整页只留真正能装的 Node.js；磁力与 PHP 两端
    // 都没有运行时，入口暂时隐藏（子页保留待后续支持）。
    // 「TVBox 兼容环境」入口卡只在电脑端保留。
    expect(find.text('TVBox 兼容环境'), findsNothing);
    expect(find.text('磁力播放'), findsNothing);
    expect(find.text('Node.js 运行环境'), findsOneWidget);
    expect(find.text('PHP 运行环境'), findsNothing);

    await openRow(tester, 'Node.js 运行环境');
    expect(find.text('从文件安装'), findsOneWidget);
  });
}
