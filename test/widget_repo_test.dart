import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/widgets/widget_center.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';
import 'package:lai_cui_ba/services/widgets/widget_runtime.dart';
import 'package:lai_cui_ba/ui/custom/section_data.dart';
import 'package:lai_cui_ba/ui/custom/widget_repo_settings.dart'
    show
        addressDialogCloseKey,
        addressDialogConfirmKey,
        addressDialogFieldKey,
        addressDialogShellKey,
        groupDialogCloseKey,
        groupDialogConfirmKey,
        groupDialogFieldKey,
        groupDialogShellKey,
        proxyDialogCloseKey,
        proxyDialogConfirmKey,
        proxyDialogPassKey,
        proxyDialogShellKey,
        proxyDialogUrlKey,
        proxyDialogUserKey,
        widgetLogsCloseKey,
        widgetLogsShellKey;
import 'package:lai_cui_ba/ui/custom/widget_search_dialog.dart';
import 'package:lai_cui_ba/ui/custom/widgets_settings_page.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart' show LcbDialogShell;

class _FakeRuntime implements WidgetRuntimeApi {
  Map<String, dynamic>? lastParams;

  @override
  Future<WidgetMeta> meta(String scriptPath) async => const WidgetMeta(
    id: 'fixture_widget',
    title: '测试组件',
    description: '本地夹具',
    modules: [
      WidgetModuleMeta(
        id: 'popular',
        title: '热门',
        functionName: 'getPopular',
        type: 'media_list',
        params: [
          {'name': 'keyword', 'label': '关键词', 'type': 'string'},
        ],
      ),
    ],
  );

  @override
  Future<WidgetLoadResult> load(
    String scriptPath,
    String functionName,
    Map<String, dynamic> params,
  ) async {
    if (functionName != 'getPopular') throw StateError('function not found');
    lastParams = params;
    return const WidgetLoadResult(
      items: [
        {
          'id': 'fixture-1',
          'title': '夹具影片一',
          'image': 'https://example.com/1.webp',
          'mediaType': 'movie',
          'videoUrl': 'https://example.com/1.m3u8',
        },
        {
          'id': 'fixture-2',
          'title': '夹具影片二',
          'link': 'https://example.com/detail/2',
        },
      ],
      logs: ['widget fixture page 1'],
    );
  }

  @override
  Future<WidgetDetail?> detail(String scriptPath, String link) async =>
      const WidgetDetail(
        title: '夹具详情',
        lines: [WidgetLine(name: '组件', url: 'https://example.com/detail.m3u8')],
      );

  @override
  Future<void> applyProxy(WidgetProxy proxy) async {}

  @override
  String get recentLog => '[组件] widget fixture page 1';

  @override
  Future<void> dispose() async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('本地脚本导入成仓库，分组/删除都改的是本机数据', () async {
    final store = await AppStore.load();
    store.widgets = _FakeRuntime();

    final repo = await WidgetCenter.importAddress(
      store,
      'test/fixtures/widget_sample.js',
    );
    expect(repo, isNotNull);
    expect(repo!.displayName, '测试组件');
    expect(WidgetCenter.widgets(store).single.modules.single.functionName, 'getPopular');

    await WidgetCenter.setWidgetGroup(store, 'fixture_widget', '影视');
    expect(WidgetCenter.widgets(store).single.group, '影视');

    await WidgetCenter.deleteRepo(store, repo.id);
    expect(WidgetCenter.repos(store), isEmpty);
    expect(WidgetCenter.widgets(store), isEmpty);
  });

  test('组件区域拿到组件片单；组件被删后如实说清', () async {
    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await WidgetCenter.importAddress(
      store,
      'test/fixtures/widget_sample.js',
    );

    const section = PageSection(
      id: 's',
      source: SectionSource.widget,
      widgetId: 'fixture_widget',
      moduleId: 'popular',
    );
    final data = await SectionDataLoader.load(store, section);
    expect(data.failed, isFalse);
    expect(data.items.first.title, '夹具影片一');
    expect(data.items.length, 2);
    expect(
      data.items.first.playLines.single.episodes.single.url,
      'https://example.com/1.m3u8',
    );

    final linkItem = data.items.last;
    expect(linkItem.id, 'https://example.com/detail/2');
    expect(linkItem.siteKey, 'widget:fixture_widget');
    final detail = await store.detailReal(linkItem);
    expect(detail?.playLines.single.episodes.single.url, 'https://example.com/detail.m3u8');
    expect(detail?.title, '夹具详情');

    await WidgetCenter.deleteRepo(store, WidgetCenter.repos(store).single.id);
    final gone = await SectionDataLoader.load(store, section);
    expect(gone.error, '组件仓库或数据源已被删除');
  });

  test('搜索参数按组件元数据生成并原样传给函数', () async {
    final store = await AppStore.load();
    final runtime = _FakeRuntime();
    store.widgets = runtime;
    await WidgetCenter.importAddress(
      store,
      'test/fixtures/widget_sample.js',
    );
    final widget = WidgetCenter.widgets(store).single;
    expect(widget.modules.single.params.single['name'], 'keyword');

    const section = PageSection(
      id: 's',
      source: SectionSource.widget,
      widgetId: 'fixture_widget',
      moduleId: 'popular',
      params: {'keyword': '海'},
    );
    expect(PageSection.fromJson(section.toJson()).params['keyword'], '海');
    await SectionDataLoader.load(store, section);
    expect(runtime.lastParams?['keyword'], '海');
  });

  test('代理只在本机，不进备份', () async {
    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await WidgetCenter.setProxy(
      store,
      const WidgetProxy(url: 'http://127.0.0.1:7890'),
    );
    expect(WidgetCenter.proxy(store).url, 'http://127.0.0.1:7890');
    expect(
      jsonEncode(store.exportBundle()['settings']).contains('widgetProxy'),
      isFalse,
    );
    expect(WidgetCenter.recentLogs(store).single, contains('widget fixture'));
  });

  test('JSON 仓库索引会逐项导入', () async {
    final dir = Directory.systemTemp.createTempSync('lcb_widget_index_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final index = File('${dir.path}${Platform.pathSeparator}index.json');
    await index.writeAsString(
      jsonEncode([
        {
          'url': 'test/fixtures/widget_sample.js',
          'name': '索引里的组件',
        },
      ]),
    );

    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await WidgetCenter.importAddress(store, index.path);
    expect(WidgetCenter.repos(store).single.displayName, '索引里的组件');
  });

  testWidgets('设置页摆出组件仓库入口与空态', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomPagesSettings()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('组件仓库与自定义首页页面'), findsOneWidget);
    expect(find.text('导入组件仓库'), findsOneWidget);
    expect(find.text('选择组件脚本'), findsOneWidget);
    expect(find.text('还没有导入组件仓库'), findsOneWidget);
  });

  testWidgets('组件搜索表单按模块参数生成，并把结果列出来', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await tester.runAsync(
      () => WidgetCenter.importAddress(
        store,
        'test/fixtures/widget_sample.js',
      ),
    );
    final widget = WidgetCenter.widgets(store).single;
    const section = PageSection(
      id: 's',
      source: SectionSource.widget,
      widgetId: 'fixture_widget',
      moduleId: 'popular',
    );

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => WidgetSearchDialog(
                  section: section,
                  widget: widget,
                  module: widget.modules.single,
                ),
              ),
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();
    // 统一外壳：1.1.9「搜索作品」标题 + 24px 灰圆关闭钮在最右。
    expect(find.byKey(WidgetSearchDialog.shellKey), findsOneWidget);
    expect(find.text('搜索作品 · 测试组件'), findsOneWidget);
    expect(find.byKey(WidgetSearchDialog.closeKey), findsOneWidget);
    final shell = tester.getRect(find.byKey(WidgetSearchDialog.shellKey));
    final close = tester.getRect(find.byKey(WidgetSearchDialog.closeKey));
    expect(shell.width, 558);
    expect(close.right, lessThan(shell.right));
    expect(shell.right - close.right, lessThan(24));
    expect(find.text('关键词'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '海');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('夹具影片一'), findsOneWidget);
    expect(find.text('夹具影片二'), findsOneWidget);
  });

  testWidgets('组件仓库地址弹框走统一外壳', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomPagesSettings()),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('导入组件仓库'));
    await tester.pumpAndSettle();

    // 统一外壳：558 宽白卡、灰圆关闭钮贴最右、标题与内容 15px 间距。
    expect(find.byType(LcbDialogShell), findsOneWidget);
    expect(find.byKey(addressDialogShellKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(addressDialogShellKey),
        matching: find.text('导入组件仓库'),
      ),
      findsOneWidget,
    );
    final shell = tester.getRect(find.byKey(addressDialogShellKey));
    final close = tester.getRect(find.byKey(addressDialogCloseKey));
    expect(shell.width, 558);
    expect(close.right, lessThan(shell.right));
    expect(shell.right - close.right, lessThan(24));

    // 1.1.9 的说明 + 浅灰 48 输入框 + 整条 50 紫按钮。
    expect(
      find.descendant(
        of: find.byKey(addressDialogShellKey),
        matching: find.textContaining('填写组件脚本'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(addressDialogShellKey),
        matching: find.textContaining('REXENC 模块会提交'),
      ),
      findsOneWidget,
    );
    final field = find.byKey(addressDialogFieldKey);
    expect(tester.getRect(field).height, 48);
    final confirm = find.byKey(addressDialogConfirmKey);
    expect(tester.getRect(confirm).height, 50);
    expect(find.text('导入'), findsOneWidget);

    // 取消不改变内容；填入地址后按钮把 trim 过的字符串返回给调用方。
    await tester.enterText(find.byType(TextField), '  https://x/y.js  ');
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.byType(LcbDialogShell), findsNothing);
  });

  testWidgets('组件分组弹框走统一外壳', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await tester.runAsync(
      () => WidgetCenter.importAddress(
        store,
        'test/fixtures/widget_sample.js',
      ),
    );

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'SimHei'),
          home: const Scaffold(
            body: SingleChildScrollView(child: CustomPagesSettings()),
          ),
        ),
      ),
    );
    await tester.pump();

    // 组件行的「分组」打开弹框。
    await tester.ensureVisible(find.text('分组'));
    await tester.tap(find.text('分组'));
    await tester.pumpAndSettle();

    expect(find.byType(LcbDialogShell), findsOneWidget);
    expect(find.byKey(groupDialogShellKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(groupDialogShellKey),
        matching: find.text('组件分组'),
      ),
      findsOneWidget,
    );
    final shell = tester.getRect(find.byKey(groupDialogShellKey));
    final close = tester.getRect(find.byKey(groupDialogCloseKey));
    expect(shell.width, 558);
    expect(close.right, lessThan(shell.right));
    expect(shell.right - close.right, lessThan(24));

    // 浅灰 48 输入框预填当前分组，整条 50 紫「保存」按钮。
    expect(tester.getRect(find.byKey(groupDialogFieldKey)).height, 48);
    expect(tester.getRect(find.byKey(groupDialogConfirmKey)).height, 50);
    expect(find.text('保存'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(groupDialogShellKey),
        matching: find.byType(TextField),
      ),
      '影视分组',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(WidgetCenter.widgets(store).single.group, '影视分组');
  });

  testWidgets('组件代理弹框走统一外壳', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomPagesSettings()),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.text('组件代理'));
    await tester.tap(find.text('组件代理'));
    await tester.pumpAndSettle();

    expect(find.byType(LcbDialogShell), findsOneWidget);
    expect(find.byKey(proxyDialogShellKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(proxyDialogShellKey),
        matching: find.text('组件代理'),
      ),
      findsOneWidget,
    );
    final shell = tester.getRect(find.byKey(proxyDialogShellKey));
    final close = tester.getRect(find.byKey(proxyDialogCloseKey));
    expect(shell.width, 558);
    expect(close.right, lessThan(shell.right));
    expect(shell.right - close.right, lessThan(24));

    // 三个浅灰 48 输入框 + 说明 + 整条 50 紫按钮。
    expect(tester.getRect(find.byKey(proxyDialogUrlKey)).height, 48);
    expect(tester.getRect(find.byKey(proxyDialogUserKey)).height, 48);
    expect(tester.getRect(find.byKey(proxyDialogPassKey)).height, 48);
    expect(tester.getRect(find.byKey(proxyDialogConfirmKey)).height, 50);
    expect(find.textContaining('只代理这个组件脚本发出的请求'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(proxyDialogUrlKey),
        matching: find.byType(TextField),
      ),
      'http://127.0.0.1:7890',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(WidgetCenter.proxy(store).url, 'http://127.0.0.1:7890');
  });

  testWidgets('组件日志走统一外壳，真实日志只读展示', (tester) async {
    final store = await AppStore.load();
    store.widgets = _FakeRuntime();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomPagesSettings()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('组件日志'));
    await tester.tap(find.text('组件日志'));
    await tester.pumpAndSettle();

    expect(find.byKey(widgetLogsShellKey), findsOneWidget);
    expect(find.byKey(widgetLogsCloseKey), findsOneWidget);
    expect(
      tester.widget<Container>(find.byKey(widgetLogsShellKey))
          .constraints?.maxWidth,
      558,
      reason: '组件日志与 1.1.9 其他弹框同为 558 白卡',
    );
    // 设置页入口行 + 弹框标题各一个「组件日志」。
    expect(find.text('组件日志'), findsNWidgets(2));
    // 真实日志来自 runtime，不造假。
    expect(find.textContaining('widget fixture'), findsOneWidget);
    // 只读展示：没有底部关闭按钮，右上灰圆钮是唯一退出入口。
    expect(find.widgetWithText(TextButton, '关闭'), findsNothing);
  });

  testWidgets('组件日志无日志时如实空态', (tester) async {
    final store = await AppStore.load();
    // 不设 widgets runtime → recentLogs 为空。
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomPagesSettings()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('组件日志'));
    await tester.tap(find.text('组件日志'));
    await tester.pumpAndSettle();

    expect(find.byKey(widgetLogsShellKey), findsOneWidget);
    expect(
      find.text('本次启动后组件还没有输出日志'),
      findsOneWidget,
      reason: '空态文案取自 1.1.9 明文 13953 行',
    );
  });
}
