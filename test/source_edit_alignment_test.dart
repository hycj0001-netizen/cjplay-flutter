// 1.1.9「编辑资源」表单对齐：558×713 统一外壳、49px #EFEFF2 输入行、
// 原版字段顺序与逐字文案。站点检测是项目保留的超越项。
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';
import 'package:lai_cui_ba/ui/widgets/source_dialogs.dart';

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.addSource(
    const SourceInfo(
      id: 'edit-align',
      type: 'tvbox',
      name: '豆儿猫源',
      url: 'https://example.com/config.js',
      sites: [
        SiteInfo(key: 'emby', name: 'Emby', api: 'emby'),
        SiteInfo(key: 'alist', name: 'Alist', api: 'alist'),
      ],
    ),
  );
  return store;
}

Widget _host(AppStore store) => StoreScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () =>
                    showEditSourceDialog(context, store.sources.first),
                child: const Text('open'),
              ),
            ),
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

  Future<void> open(WidgetTester tester, AppStore store) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(store));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('走统一外壳：558 宽、16 圆角、28 关闭钮、15px 标题间距',
      (tester) async {
    await open(tester, await _store());

    final shell = tester.widget<Container>(
      find.byKey(const ValueKey('edit-source-shell')),
    );
    expect(shell.constraints?.maxWidth, 558);
    final decoration = shell.decoration! as BoxDecoration;
    expect(decoration.color, Colors.white);
    expect(decoration.borderRadius, const BorderRadius.all(Radius.circular(16)));

    expect(find.text('编辑资源'), findsOneWidget);
    final close = tester.widget<GestureDetector>(
      find.byKey(const ValueKey('edit-source-close')),
    );
    final disc = close.child! as Container;
    expect(disc.constraints?.maxWidth, 28);
    expect(disc.constraints?.maxHeight, 28);
    expect(LcbDialogShell.titleGap, 15);

    // 内容区上限是原版 713 卡片的 661 内容高度。默认展开态内容超限，
    // 所以撑到上限；折叠态另用一个测试验证会收缩、不再留底部空白。
    final content = tester.widget<ConstrainedBox>(
      find.byKey(const ValueKey('edit-source-content')),
    );
    expect(content.constraints.maxHeight, 661);
    expect(
      tester.getSize(find.byKey(const ValueKey('edit-source-content'))).height,
      661,
    );
  });

  testWidgets('名称、分组、地址三行是 49px #EFEFF2 圆角输入框', (tester) async {
    await open(tester, await _store());

    final expected = {
      'name': '名称',
      'group': '分组（不填按类型自动分组）',
      'url': '配置地址（可留空，粘贴添加的源没有地址）',
    };
    for (final entry in expected.entries) {
      expect(
        tester.getSize(
          find.descendant(
            of: find.byKey(ValueKey('edit-source-${entry.key}')),
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is BoxDecoration,
            ),
          ),
        ).height,
        49,
        reason: '${entry.key} row height',
      );
      // 底色由外层 Container 兜住 49px：TextField 的 filled 在 isDense 下
      // 只画到内容高度（实测 20px），必须锁住容器而不是 TextField 的装饰。
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byKey(ValueKey('edit-source-${entry.key}')),
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.decoration is BoxDecoration,
          ),
        ),
      );
      final boxDeco = box.decoration! as BoxDecoration;
      expect(boxDeco.color, LcbColors.searchFill);
      expect(boxDeco.borderRadius, const BorderRadius.all(Radius.circular(13)));

      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey('edit-source-${entry.key}')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.decoration!.hintText, entry.value);
      // 1.1.9 逐像素量取：占位文字 #98989D。
      expect(field.decoration!.hintStyle?.color, const Color(0xFF98989D));

      // 前缀图标深灰 #6E6E73、清除圆钮 #BFBFC2。
      final icons = find.descendant(
        of: find.byKey(ValueKey('edit-source-${entry.key}')),
        matching: find.byType(Icon),
      );
      final prefix = tester.widget<Icon>(icons.first);
      expect(prefix.color, const Color(0xFF6E6E73));
      expect(prefix.size, 17);
      if (icons.evaluate().length > 1) {
        final clear = tester.widget<Icon>(icons.last);
        expect(clear.icon, CupertinoIcons.xmark_circle_fill);
        expect(clear.color, const Color(0xFFBFBFC2));
      }
    }
  });

  testWidgets('原版字段与副标题逐字对齐，保存说明在底部', (tester) async {
    await open(tester, await _store());

    for (final text in [
      '源图标',
      '使用源自带图标；没有时显示默认图标',
      '导出 / 分享这个源',
      '打包成资源包发给别人或留作备份；从文件导入的源也能导出源文件',
      '保存',
      '保存前会拉取一次配置。支持明文 JSON 与图片伪装的配置，目前可用的是 jar 爬虫类平台。',
    ]) {
      expect(find.text(text), findsOneWidget, reason: 'missing $text');
    }
    // 1.1.9 没有这 5 个字段，本轮只对齐已有字段，不放假开关。
    for (final text in ['备用地址', '首页分类', '搜索优先级', '直播频道', '网络代理']) {
      expect(find.text(text), findsNothing, reason: 'unimplemented $text');
    }
  });

  testWidgets('平台列表默认展开，弹框内统一叫平台，超越项仍在', (tester) async {
    final store = await _store();
    await open(tester, store);

    // 用户口径：打开即展开，不再需要点一次摘要；叫法统一成「平台」。
    expect(find.text('搜索平台'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-source-site-summary')),
        findsOneWidget);
    final summary = tester.widget<Text>(
      find.byKey(const ValueKey('edit-source-site-summary')),
    );
    expect(summary.data, contains('平台'));
    expect(summary.data, isNot(contains('站点')));
    expect(find.text('一键检测'), findsOneWidget);
    expect(find.text('没有匹配的站点'), findsNothing);

    // 搜索框与列表项当前高度都是 44、圆角 13。
    final searchBox = tester.widget<Container>(
      find.byKey(const ValueKey('edit-source-site-search')),
    );
    expect(
      (searchBox.decoration! as BoxDecoration).borderRadius,
      const BorderRadius.all(Radius.circular(13)),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('edit-source-site-search'))).height,
      44,
    );
    expect(
      find.byWidgetPredicate((w) => w is SizedBox && w.height == 44),
      findsWidgets,
    );
    // 分隔线必须肉眼可见：cardDivider(#F0F0F3) 对 #F6F6F8 只差 6 个色阶，
    // 实测截图完全看不见，改用 divider(#E9E9EC)。
    expect(find.byWidgetPredicate(
      (w) => w is Divider && w.color == LcbColors.divider,
    ), findsWidgets);
    expect(find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == LcbColors.cardDivider,
    ), findsNothing);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('edit-source-group')),
        matching: find.byType(TextField),
      ),
      '我的分组',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(store.sources.first.groupName, '我的分组');
  });

  testWidgets('折叠平台列表后卡片收缩、不再留底部空白', (tester) async {
    await open(tester, await _store());
    final contentKey = find.byKey(const ValueKey('edit-source-content'));
    expect(tester.getSize(contentKey).height, 661);

    // 点摘要折叠平台列表。
    await tester.tap(
      find.byKey(const ValueKey('edit-source-site-summary')),
    );
    await tester.pumpAndSettle();

    expect(find.text('搜索平台'), findsNothing);
    final collapsed = tester.getSize(contentKey).height;
    // 折叠态内容只有四个字段 + 摘要 + 固定底栏，远小于 661 上限。
    expect(collapsed, lessThan(560));
    // 保存按钮不需要滚动就在可视区内。
    expect(tester.getRect(find.text('保存')).bottom, lessThan(1040));
  });
}
