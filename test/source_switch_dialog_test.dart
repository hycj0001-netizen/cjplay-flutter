import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/source_switch_dialog.dart';

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.addSource(
    const SourceInfo(
      id: 'switch-a',
      type: 'tvbox',
      name: '测试影视源',
      url: '',
      homeSite: 'nodejs_jianpian',
      sites: [
        SiteInfo(key: 'nodejs_jianpian', name: '「直」荐片'),
        SiteInfo(key: 'nodejs_douban', name: '「荐」豆瓣'),
        SiteInfo(key: 'nodejs_wanou', name: '「盘」玩偶'),
      ],
    ),
  );
  await store.addSource(
    const SourceInfo(
      id: 'switch-b',
      type: 'cat',
      name: '第二个源',
      url: '',
      sites: [SiteInfo(key: 'x', name: '站点 X')],
    ),
  );
  await store.selectSource('switch-a');
  return store;
}

Future<void> _open(
  WidgetTester tester,
  AppStore store, {
  SourceSwitchTab tab = SourceSwitchTab.source,
}) async {
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showSourceSwitchDialog(context, initialTab: tab),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('默认资源页：标题/勾选/副标题按 1.1.9 合并弹框', (tester) async {
    final store = await _store();
    await _open(tester, store);

    expect(find.byKey(const ValueKey('source-switch-shell')), findsOneWidget);
    expect(find.text('切换资源'), findsOneWidget);
    expect(find.text('切换平台'), findsNothing);
    expect(find.text('测试影视源'), findsOneWidget);
    expect(find.text('第二个源'), findsOneWidget);
    // 选中项带勾选，副标题给出真实站点数，不是占位文案。
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget);
    expect(find.text('TVBox · 3 个站点'), findsOneWidget);
    // 说明行只属于平台页，资源页是纯列表。
    expect(find.textContaining('只记住当前资源的首页选择'), findsNothing);
  });

  testWidgets('关闭钮固定在标题行最右，工具圆钮紧跟标题', (tester) async {
    final store = await _store();
    await _open(tester, store);

    final title = tester.getRect(find.text('切换资源'));
    final flip = tester.getRect(find.byKey(const ValueKey('source-switch-flip')));
    final search = tester.getRect(
      find.byKey(const ValueKey('source-switch-search-src')),
    );
    final close = tester.getRect(
      find.byKey(const ValueKey('source-switch-close')),
    );
    final shell = tester.getRect(
      find.byKey(const ValueKey('source-switch-shell')),
    );

    // 工具圆钮紧跟标题（左侧），关闭钮独立在最右，与所有弹框一致。
    expect(flip.left, greaterThan(title.right));
    expect(search.left, greaterThan(flip.right));
    // 1.1.9 量取：工具圆钮 34px、淡紫图标；关闭钮 28px 灰。
    expect(flip.width, 34);
    expect(flip.height, 34);
    expect(close.width, 28);
    expect(close.height, 28);
    expect(tester.widget<Icon>(find.descendant(
      of: find.byKey(const ValueKey('source-switch-flip')),
      matching: find.byType(Icon),
    )).color, LcbColors.primaryDim);
    expect(close.left, greaterThan(search.right + 20),
        reason: '关闭钮与工具圆钮之间要留白，不能堆在一起');
    expect(shell.right - close.right, lessThan(24),
        reason: '关闭钮贴近外壳右边缘');

    // 平台页多两个工具圆钮，关闭钮仍在最右。
    await tester.tap(find.byKey(const ValueKey('source-switch-flip')));
    await tester.pumpAndSettle();
    final close2 = tester.getRect(
      find.byKey(const ValueKey('source-switch-close')),
    );
    final layout = tester.getRect(
      find.byKey(const ValueKey('source-switch-layout')),
    );
    expect(close2.left, greaterThan(layout.right + 20));
  });

  testWidgets('↔ 在资源与平台间互换，标题与控件随页切换', (tester) async {
    final store = await _store();
    await _open(tester, store);

    expect(find.byKey(const ValueKey('source-switch-layout')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('source-switch-flip')));
    await tester.pumpAndSettle();

    expect(find.text('切换平台'), findsOneWidget);
    expect(find.text('切换资源'), findsNothing);
    expect(find.byKey(const ValueKey('source-switch-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('source-switch-locate')), findsOneWidget);
    // 平台页：自定义组件折叠组 + TMDB 分组 + 当前资源的真实站点。
    expect(find.byKey(const ValueKey('source-switch-custom-fold')), findsOneWidget);
    expect(find.text('TMDB'), findsOneWidget);
    expect(find.text('趋势、电影与剧集推荐'), findsOneWidget);
    expect(find.text('「直」荐片'), findsOneWidget);
    expect(find.text('「荐」豆瓣'), findsOneWidget);
    expect(find.text('「盘」玩偶'), findsOneWidget);
    expect(find.textContaining('只记住当前资源的首页选择'), findsOneWidget);
  });

  testWidgets('平台页点击站点即切换 homeSite 并关闭', (tester) async {
    final store = await _store();
    await _open(tester, store, tab: SourceSwitchTab.platform);

    await tester.tap(find.byKey(const ValueKey('source-switch-site-nodejs_douban')));
    await tester.pumpAndSettle();

    expect(store.sources.firstWhere((s) => s.id == 'switch-a').homeSite, 'nodejs_douban');
    expect(find.text('切换平台'), findsNothing);
  });

  testWidgets('布局圆钮切换列表/网格，站点仍可点选', (tester) async {
    final store = await _store();
    await _open(tester, store, tab: SourceSwitchTab.platform);

    // 列表态有分隔线，网格态胶囊高度不同。
    expect(find.byKey(const ValueKey('source-switch-site-nodejs_douban')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('source-switch-layout')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('source-switch-site-nodejs_douban')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('source-switch-site-nodejs_wanou')));
    await tester.pumpAndSettle();
    expect(store.sources.firstWhere((s) => s.id == 'switch-a').homeSite, 'nodejs_wanou');
  });

  testWidgets('搜索圆钮展开输入框并按名称过滤站点', (tester) async {
    final store = await _store();
    await _open(tester, store, tab: SourceSwitchTab.platform);

    await tester.tap(
      find.byKey(const ValueKey('source-switch-search-site')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), '豆瓣');
    await tester.pumpAndSettle();
    expect(find.text('「荐」豆瓣'), findsOneWidget);
    expect(find.text('「盘」玩偶'), findsNothing);
  });

  testWidgets('自定义组件折叠组展开后可回到资源自己的首页', (tester) async {
    final store = await _store();
    await _open(tester, store, tab: SourceSwitchTab.platform);

    await tester.tap(find.byKey(const ValueKey('source-switch-custom-fold')));
    await tester.pumpAndSettle();
    expect(find.text('使用资源自己的首页'), findsOneWidget);
  });

  testWidgets('定位圆钮把选中的站点滚回可视区', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final sites = [
      for (var i = 0; i < 30; i++) SiteInfo(key: 'site_$i', name: '站点 $i'),
    ];
    await store.addSource(SourceInfo(
      id: 'many',
      type: 'tvbox',
      name: '多站点源',
      url: '',
      homeSite: 'site_3',
      sites: sites,
    ));
    await store.selectSource('many');
    await _open(tester, store, tab: SourceSwitchTab.platform);

    final listFinder = find.byType(ListView);
    // 向上拖大距离把靠前的选中项顶出视口顶部。
    await tester.drag(listFinder, const Offset(0, -3000));
    await tester.pumpAndSettle();

    final selected = find.byKey(const ValueKey('source-switch-site-site_3'));
    expect(selected, findsOneWidget);
    final viewport = tester.getRect(listFinder);
    final before = tester.getRect(selected);
    // 滚到底部后，靠前的选中项已被顶到视口上方。
    expect(before.bottom, lessThan(viewport.top));

    await tester.tap(find.byKey(const ValueKey('source-switch-locate')));
    await tester.pumpAndSettle();

    final after = tester.getRect(selected);
    expect(after.top, greaterThanOrEqualTo(viewport.top - 1),
        reason: '定位后选中项应回到视口内');
    expect(after.bottom, lessThanOrEqualTo(viewport.bottom + 1),
        reason: '定位后选中项应完整可见');
  });

  testWidgets('选中项被搜索过滤后，定位先清搜索再滚到它', (tester) async {
    final store = await _store();
    await _open(tester, store, tab: SourceSwitchTab.platform);

    // 当前选中「「直」荐片」，用一个不含它的词过滤，选中项暂时消失。
    await tester.tap(find.byKey(const ValueKey('source-switch-search-site')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '豆瓣');
    await tester.pumpAndSettle();
    expect(find.text('「直」荐片'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('source-switch-locate')));
    await tester.pumpAndSettle();

    // 搜索框已收起、选中项重新出现。
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('source-switch-site-nodejs_jianpian')),
        findsOneWidget);
  });

  testWidgets('资源页点击资源即切换并关闭', (tester) async {
    final store = await _store();
    await _open(tester, store);

    await tester.tap(find.byKey(const ValueKey('source-switch-item-switch-b')));
    await tester.pumpAndSettle();

    expect(store.currentSourceId, 'switch-b');
    expect(find.text('切换资源'), findsNothing);
  });

  testWidgets('切换资源和平台的可点行、工具圆钮、关闭钮都有手型光标', (tester) async {
    final store = await _store();
    await _open(tester, store);

    MouseRegion regionOf(ValueKey<String> key) => tester.widget<MouseRegion>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(MouseRegion),
          ).first,
        );

    expect(regionOf(const ValueKey('source-switch-item-switch-b')).cursor,
        SystemMouseCursors.click);
    expect(regionOf(const ValueKey('source-switch-flip')).cursor,
        SystemMouseCursors.click);
    expect(regionOf(const ValueKey('source-switch-close')).cursor,
        SystemMouseCursors.click);

    await tester.tap(find.byKey(const ValueKey('source-switch-flip')));
    await tester.pumpAndSettle();
    expect(regionOf(const ValueKey('source-switch-site-nodejs_douban')).cursor,
        SystemMouseCursors.click);
    expect(regionOf(const ValueKey('source-switch-custom-fold')).cursor,
        SystemMouseCursors.click);
    expect(regionOf(const ValueKey('source-switch-locate')).cursor,
        SystemMouseCursors.click);
  });
}
