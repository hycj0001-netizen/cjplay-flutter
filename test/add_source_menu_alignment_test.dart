// 1.1.9「添加资源」弹框对齐：白卡 558、统一标题栏、三组圆角卡片、
// 36px 彩色圆钮与 65/16 缩进的分隔线。WebDAV 是本项目保留的超越项。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/ui/widgets/add_source_menu.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

Widget _host() => MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showAddSourceMenu(context),
            child: const Text('open'),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    RemoteFocusRegistry.dialogDepth = 0;
    RemoteFocusRegistry.focusSidebarCallback = null;
    RemoteFocusRegistry.unregisterSidebar();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('白卡、标题与关闭钮走统一外壳的基线尺寸', (tester) async {
    await open(tester);

    final shell = tester.widget<Container>(
      find.byKey(const ValueKey('add-source-shell')),
    );
    expect(shell.constraints?.maxWidth, 558);
    expect(shell.decoration, isA<BoxDecoration>());
    final decoration = shell.decoration! as BoxDecoration;
    expect(decoration.color, Colors.white);
    expect(decoration.borderRadius, const BorderRadius.all(Radius.circular(16)));

    expect(find.text('添加资源'), findsOneWidget);
    final close = tester.widget<GestureDetector>(
      find.byKey(const ValueKey('add-source-close')),
    );
    final closeDisc = close.child! as Container;
    expect(closeDisc.constraints?.maxWidth, 28);
    expect(closeDisc.constraints?.maxHeight, 28);

    // 标题与内容之间沿用外壳约定的 15px，由 child 首部自己补。
    expect(find.byKey(const ValueKey('add-source-shell')), findsOneWidget);
    expect(LcbDialogShell.titleGap, 15);
  });

  testWidgets('九项原版文案逐字对齐，WebDAV 仍在服务器组', (tester) async {
    await open(tester);

    for (final group in ['媒体服务器', '影视源', '从本地导入']) {
      expect(find.text(group), findsOneWidget, reason: 'missing $group');
    }
    for (final entry in [
      'Emby 服务器',
      '飞牛影视 / Jellyfin',
      'TVBox 影视源',
      '直播频道',
      '粘贴站点 / 配置文本',
      '导入文件',
      '导入直播列表文件',
      '导入文件夹里的源',
      '从 ZIP 本地包导入',
      // 超越项：原版没有，但用户明确要求保留已有能力。
      'WebDAV / AList 网盘',
    ]) {
      expect(find.text(entry), findsOneWidget, reason: 'missing $entry');
    }
    for (final subtitle in [
      '用账号登录自己的或朋友分享的 Emby',
      '飞牛 NAS（fnOS）影视与 Jellyfin 服务器',
      'jar、js、Python、采集站与远程接口，兼容环境自动启动',
      'M3U / TXT 直播列表地址',
      '配置里的一个或几个站点（{"key":"...","api":"..."}，含 .js 源），或整份配置 JSON',
      'py / js / TVBox 配置 / 直播列表，可多选',
      '本地 M3U / TXT 直播源，可多选',
      '递归导入文件夹中的 py / js / json / txt / m3u / 猫源 bundle',
      'TVBox 本地包、猫源本地包、drpy-node（DS）本地包（需 Node.js 插件）',
      'AList、群晖、坚果云等共享目录，按目录当片单',
    ]) {
      expect(find.text(subtitle), findsOneWidget, reason: 'missing $subtitle');
    }
  });

  testWidgets('分组题注、彩色圆钮与分隔线都按 1.1.9 量取', (tester) async {
    await open(tester);

    for (final group in ['media', 'source', 'local']) {
      final padding = tester.widget<Padding>(
        find.byKey(ValueKey('add-source-group-$group')),
      );
      final label = padding.child! as Text;
      expect(label.style?.color, LcbColors.settingsQuiet);
      expect(padding.padding, const EdgeInsets.only(left: 9, bottom: 8));
    }

    for (final action in AddSourceAction.values) {
      final icon = tester.widget<Container>(
        find.byKey(ValueKey('add-source-icon-${action.name}')),
      );
      expect(icon.constraints?.maxWidth, 36);
      expect(icon.constraints?.maxHeight, 36);
    }

    final row = tester.widget<Container>(
      find.byKey(const ValueKey('add-source-row-emby')),
    );
    expect(
      row.padding,
      const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
    );

    final divider = tester.widget<Divider>(
      find.byKey(const ValueKey('add-source-divider-media-1')),
    );
    expect(divider.indent, 65);
    expect(divider.endIndent, 16);
    expect(divider.color, const Color(0xFFEDEDF0));
  });

  testWidgets('点条目仍把真实动作交回调用方', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('add-source-row-emby')));
    await tester.pumpAndSettle();

    // Emby 表单由真实动作打开，而不是菜单里写死的假入口。
    expect(find.text('添加资源'), findsNothing);
    expect(find.text('Emby 服务器'), findsWidgets);
  });
}
