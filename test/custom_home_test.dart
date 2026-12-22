import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/widgets/widget_center.dart';
import 'package:lai_cui_ba/services/widgets/widget_models.dart';
import 'package:lai_cui_ba/ui/custom/page_editor.dart'
    show pageNameDialogFieldKey, pageNameDialogShellKey;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('自定义页面设为首页后 shell 展示真实页面', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await WidgetCenter.savePage(
      store,
      const CustomPage(id: 'p1', name: '我的页面'),
    );
    await WidgetCenter.setHomePage(store, 'p1');
    expect(WidgetCenter.homePage(store)?.name, '我的页面');

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    // Shell is now showing the custom page, not the source's own rails.
    expect(find.text('这个页面还没有组件'), findsOneWidget);

    await WidgetCenter.setHomePage(store, null);
    await tester.pumpAndSettle();
    expect(WidgetCenter.homePage(store), isNull);
  });

  testWidgets('新建页面走真正的编辑器，保存后设置里能看到', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('组件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建页面'));
    await tester.pumpAndSettle();

    // 1.1.9 的新页面是设置子页，标题在页头，副标题显示组件数。
    expect(find.text('新页面'), findsWidgets);
    expect(find.text('0 个组件'), findsOneWidget);
    expect(find.text('页面外观'), findsOneWidget);
    await tester.tap(find.text('名称'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '周末首页');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.checkmark_circle));
    await tester.pumpAndSettle();

    expect(WidgetCenter.pages(store).single.name, '周末首页');
  });

  testWidgets('轮播开关联动数据源：取消选择则开关回到关闭', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('组件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建页面'));
    await tester.pumpAndSettle();

    // 默认关闭，和原版「关闭后首页直接展示内容分区」一致。
    expect(find.text('启用轮播图'), findsOneWidget);
    Switch carouselSwitch() => tester.widget<Switch>(find.byType(Switch).first);
    expect(carouselSwitch().value, isFalse);
    expect(find.text('数据源'), findsNothing);

    // 打开开关联动弹出数据源选择，不是直接置位。
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text('选择数据源'), findsOneWidget);

    // 取消弹框后开关必须回到关闭，绝不留下「开了轮播却没数据源」。
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('选择数据源'), findsNothing);
    expect(carouselSwitch().value, isFalse);
    expect(find.text('数据源'), findsNothing);

    // 保存后也不落盘空轮播。
    await tester.tap(find.byIcon(CupertinoIcons.checkmark_circle));
    await tester.pumpAndSettle();
    final saved = WidgetCenter.pages(store).single;
    expect(saved.carousel.enabled, isFalse);
    expect(saved.carousel.section, isNull, reason: '没选数据源时不能造一个空 Banner');
  });

  testWidgets('1.1.9 新页面细节：图标三项、图标包网格、名称弹框', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('组件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建页面'));
    await tester.pumpAndSettle();

    // 名称弹框：原版标题与整条「确定」，不再是旧的「完成」。
    await tester.tap(find.text('名称'));
    await tester.pumpAndSettle();
    expect(find.text('页面名称'), findsOneWidget);
    expect(find.text('确定'), findsOneWidget);
    expect(find.text('完成'), findsNothing);
    final nameShell = find.byKey(pageNameDialogShellKey);
    expect(nameShell, findsOneWidget);
    expect(tester.getRect(nameShell).width, 558);
    final nameField = find.byKey(pageNameDialogFieldKey);
    expect(tester.getRect(nameField).height, 49);
    final nameFieldBox = tester.widget<Container>(nameField);
    expect(
      (nameFieldBox.decoration! as BoxDecoration).color,
      const Color(0xFFEFEFF2),
    );
    final nameConfirm = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('确定'),
        matching: find.byType(ElevatedButton),
      ),
    );
    expect(
      nameConfirm.style!.backgroundColor!.resolve({}),
      const Color(0xFF9186C2),
    );
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    // 图标弹框三项，原版没有「默认图标」那一项。
    await tester.tap(find.text('图标'));
    await tester.pumpAndSettle();
    expect(find.text('页面图标'), findsOneWidget);
    for (final label in ['图标包', '从相册选择', '从文件选择']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('默认图标'), findsNothing);

    // 图标包弹框：包名、搜索框与真实内置图标网格。
    await tester.tap(find.text('图标包'));
    await tester.pumpAndSettle();
    expect(find.text('派大星图标包'), findsOneWidget);
    expect(find.text('搜索图标名称'), findsOneWidget);
    expect(find.text('BCL 电视'), findsOneWidget);
    await tester.tap(find.text('bie'));
    await tester.pumpAndSettle();
    expect(find.text('图标包'), findsNothing);

    await tester.tap(find.byIcon(CupertinoIcons.checkmark_circle));
    await tester.pumpAndSettle();
    expect(WidgetCenter.pages(store).single.iconId, 'bie');
  });

  testWidgets('1.1.9 组件区域走选择视图 → 选择数据源 → 配置视图', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('组件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建页面'));
    await tester.pumpAndSettle();

    // 第一步是「选择视图」：原版四种视图与比例副标题都要出现。
    await tester.tap(find.byIcon(CupertinoIcons.add).last);
    await tester.pumpAndSettle();
    expect(find.text('选择视图'), findsOneWidget);
    expect(find.text('横向卡片'), findsOneWidget);
    expect(find.text('16:9 横版封面卡片'), findsOneWidget);
    expect(find.text('竖向卡片'), findsOneWidget);
    expect(find.text('2:3 竖版海报卡片'), findsOneWidget);
    expect(find.text('侧边信息卡'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    // 选中视图即关闭第一个弹框；第二步是独立的「选择数据源」弹框。
    await tester.tap(find.text('横向卡片'));
    await tester.pumpAndSettle();
    expect(find.text('选择视图'), findsNothing);
    expect(find.text('选择数据源'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);
    // 内置组件未恢复时给出恢复入口，不做点了没反应的假卡片。
    expect(find.text('未安装的内置组件'), findsOneWidget);
    expect(find.text('设置 → 组件 → 恢复内置组件库后可选'), findsWidgets);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('选择数据源'), findsNothing);
  });

  testWidgets('删除页面后首页回到资源自己的片单', (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await AppStore.load();
    await WidgetCenter.savePage(
      store,
      const CustomPage(id: 'p1', name: '我的页面'),
    );
    await WidgetCenter.setHomePage(store, 'p1');
    await WidgetCenter.deletePage(store, 'p1');
    expect(WidgetCenter.homePage(store), isNull);
    expect(WidgetCenter.pages(store), isEmpty);
  });
}
