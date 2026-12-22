import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/services/spider_client.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';
import 'package:lai_cui_ba/ui/custom/section_wizard.dart';

void main() {
  setUpAll(() => AppStore.seedSampleSource = true);
  tearDownAll(() => AppStore.seedSampleSource = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('资源卡片显示源名与源分组，且顶栏动作是纯文字单行', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    // 直接给定分类，避免 widget 测试里没有网络导致资源分组不出现。
    const categories = <SpiderClass>[
      SpiderClass(typeId: '1', name: '电影'),
    ];

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildBclTheme(),
          home: const Scaffold(
            body: Center(
              child: _OpenPicker(categories: categories),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 中性测试源 name=示例源、type=cat，未设 groupName，按类型回退成 CatVod。
    expect(find.text('示例源'), findsOneWidget);
    expect(find.text('CatVod'), findsOneWidget);
    // 不再是首页「「直」荐片」站点名和类型编号「3」。
    expect(find.text('「直」荐片'), findsNothing);

    // 顶栏「取消 / 下一步」是 GestureDetector + Text，没有 Button 外观。
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);
    final nextText = tester.widget<Text>(find.text('下一步'));
    expect(nextText.maxLines, 1);
    expect(nextText.softWrap, false);
  });

  testWidgets('配置视图的标题输入框有 Material 祖先，不再崩溃', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const choice = SectionSourceChoice(
      source: SectionSource.category,
      label: '电影',
      categoryId: '1',
      categoryName: '电影',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildBclTheme(),
        home: const Scaffold(body: _OpenConfig(choice: choice)),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 走到配置视图：TextField 需要 Material 祖先，否则 Flutter 抛
    // “No Material widget found” 红屏（真机上点下一步直接崩）。
    expect(find.text('配置视图'), findsOneWidget);
    expect(find.text('组件标题'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '我的轮播');
    expect(find.text('我的轮播'), findsOneWidget);
  });

  testWidgets('配置视图的视图调整：四控件齐全且改动写进保存结果', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const choice = SectionSourceChoice(
      source: SectionSource.category,
      label: '电影',
      categoryId: '1',
      categoryName: '电影',
    );
    PageSection? saved;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildBclTheme(),
        home: Scaffold(
          body: _OpenConfig(
            choice: choice,
            heroOnly: false,
            onSaved: (result) => saved = result,
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 原版四组：组件标题 / 视图调整 / 数据源，视图调整里五个可控件。
    expect(find.text('组件标题'), findsOneWidget);
    expect(find.text('视图调整'), findsOneWidget);
    expect(find.text('视图'), findsOneWidget);
    expect(find.text('显示排序'), findsOneWidget);
    expect(find.text('显示标题'), findsOneWidget);
    expect(find.text('显示年份'), findsOneWidget);
    expect(find.text('卡片大小'), findsOneWidget);
    expect(find.text('小'), findsOneWidget);
    expect(find.text('中'), findsOneWidget);
    expect(find.text('大'), findsOneWidget);
    // 默认三项开关：排序关、标题开、年份开。
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.length, 3);
    expect(switches[0].value, isFalse);
    expect(switches[1].value, isTrue);
    expect(switches[2].value, isTrue);

    // 改排序开关、把卡片大小切成“大”，再保存。
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('大'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.showSort, isTrue);
    expect(saved!.showTitle, isTrue);
    expect(saved!.showYear, isTrue);
    expect(saved!.cardSize, CardSize.large);
  });
}

class _OpenConfig extends StatelessWidget {
  const _OpenConfig({
    required this.choice,
    this.heroOnly = true,
    this.onSaved,
  });

  final SectionSourceChoice choice;
  final bool heroOnly;
  final ValueChanged<PageSection?>? onSaved;

  @override
  Widget build(BuildContext context) => ElevatedButton(
    onPressed: () async {
      final result = await showViewConfig(
        context,
        choice: choice,
        view: SectionView.rail,
        heroOnly: heroOnly,
      );
      onSaved?.call(result);
    },
    child: const Text('open'),
  );
}

class _OpenPicker extends StatelessWidget {
  const _OpenPicker({required this.categories});

  final List<SpiderClass> categories;

  @override
  Widget build(BuildContext context) => ElevatedButton(
    onPressed: () => showDataSourcePicker(context, categories: categories),
    child: const Text('open'),
  );
}
