import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/node_channel.dart';
import 'package:lai_cui_ba/ui/pages/home_page.dart';

void main() {
  Widget notice({
    required String? error,
    required bool nodeSetup,
    VoidCallback? onInstallNode,
    VoidCallback? onRetry,
    VoidCallback? onPickSite,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: HomeNotice(
          icon: CupertinoIcons.exclamationmark_triangle,
          title: nodeSetup ? '猫源还不能工作' : '豆儿猫源 没有答上来',
          subtitle: error ?? '宿主请求超时。',
          hint: nodeSetup
              ? '到「设置 → 第三方环境插件配置 → Node.js 运行环境」安装一次，猫源就能用了。'
              : '可以重试一次，或者换一个平台看看它有没有片单。',
          onInstallNode: onInstallNode,
          onRetry: onRetry,
          onPickSite: onPickSite,
        ),
      ),
    );
  }

  testWidgets('Node 缺失：给安装按钮，不再给无用的重试/换平台', (tester) async {
    var installed = 0;
    await tester.pumpWidget(
      notice(
        error: nodeMissingNotice,
        nodeSetup: true,
        onInstallNode: () => installed++,
        // 首页在 Node 错误下不会传这两个，反证：即便传了也不该出现重复干扰。
        onRetry: () {},
        onPickSite: () {},
      ),
    );

    expect(find.text('去安装 Node.js'), findsOneWidget);
    expect(find.text('猫源还不能工作'), findsOneWidget);
    expect(find.text(nodeMissingNotice), findsOneWidget);
    await tester.tap(find.text('去安装 Node.js'));
    expect(installed, 1);
  });

  testWidgets('手机宽度下错误卡片使用页面边距且内边距收窄', (tester) async {
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HomeNotice(
            icon: CupertinoIcons.exclamationmark_triangle,
            title: '猫源还不能工作',
            subtitle: nodeUnsupportedNotice,
          ),
        ),
      ),
    );

    final card = tester.getRect(find.byKey(const ValueKey('home-notice-card')));
    expect(card.left, 16);
    expect(card.right, 411 - 16);
    final title = tester.getRect(find.text('猫源还不能工作'));
    expect(title.left, greaterThan(card.left + 20));
  });

  testWidgets('架构不支持：只如实说明，不给安装路径和按钮', (tester) async {
    var installed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: homeFailureNotice(
            error: nodeUnsupportedNotice,
            mounted: false,
            onInstall: () => installed++,
            onRetry: () {},
            onPickSite: () {},
          ),
        ),
      ),
    );

    expect(find.text('猫源还不能工作'), findsOneWidget);
    expect(
      find.text('这台设备的架构暂不支持 Node.js 运行环境！'),
      findsOneWidget,
    );
    expect(find.text('去安装 Node.js'), findsNothing);
    expect(find.textContaining('安装一次，猫源就能用了'), findsNothing);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('普通源故障：照旧只有重试/换平台，不冒出安装按钮', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      notice(
        error: '宿主请求超时，可能平台暂时不可用。',
        nodeSetup: false,
        onRetry: () => retried++,
        onPickSite: () {},
      ),
    );

    expect(find.text('重试'), findsOneWidget);
    expect(find.text('换个平台'), findsOneWidget);
    expect(find.text('去安装 Node.js'), findsNothing);
    await tester.tap(find.text('重试'));
    expect(retried, 1);
  });

  testWidgets('站点没答上来：说加载失败并给原因，不说成站点没内容', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: homeFailureNotice(
            // 数据层的原样串，页面要去掉「首页加载失败：」这层前缀。
            error: '首页加载失败：二小 在 8 秒内没有响应',
            mounted: false,
            onInstall: () {},
            onRetry: () {},
            onPickSite: () {},
          ),
        ),
      ),
    );

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('二小 在 8 秒内没有响应'), findsOneWidget);
    expect(find.text('这里空空如也'), findsNothing);
    expect(find.text('这个站点没有推荐内容，换一个站点试试。'), findsNothing);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('换个平台'), findsOneWidget);
    expect(find.text('去安装 Node.js'), findsNothing);
  });

  testWidgets('站点答了但没片单：仍用没有推荐内容的说法', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: homeFailureNotice(
            error: null,
            mounted: false,
            onInstall: () {},
            onRetry: () {},
            onPickSite: () {},
          ),
        ),
      ),
    );

    expect(find.text('这里空空如也'), findsOneWidget);
    expect(find.text('这个站点没有推荐内容，换一个站点试试。'), findsOneWidget);
    expect(find.text('加载失败'), findsNothing);
  });
}
