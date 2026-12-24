import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/app_info.dart' show LcbAppInfo;
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/player_button_layout.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/tvbox_host.dart'
    show TvBoxHost, TvBoxPhase, TvBoxStatus;
import 'package:lai_cui_ba/services/ui_locale.dart';
import 'package:lai_cui_ba/ui/pages/settings_page.dart'
    show
        aiTranslationDialogCloseKey,
        aiTranslationDialogConfirmKey,
        aiTranslationDialogShellKey,
        widgetAddressDialogCloseKey,
        widgetAddressDialogShellKey;
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart'
    show LcbChoiceDialog;
import 'package:lai_cui_ba/ui/widgets/input_dialog.dart' show LcbInputDialog;
import 'package:lai_cui_ba/ui/widgets/input_number_dialog.dart'
    show LcbNumberInputDialog;
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart'
    show LcbDialogShell;
import 'package:lai_cui_ba/ui/widgets/subtitle_sites_settings.dart'
    show
        subtitleSiteDialogCloseKey,
        subtitleSiteDialogConfirmKey,
        subtitleSiteDialogShellKey;

Future<void> _pumpApp(WidgetTester tester, {double height = 1040}) async {
  // 每个用例都从默认简体中文起步，避免前一个用例切到英文污染界面文案。
  UiLocale.debugReset();
  tester.view.physicalSize = Size(1920, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

Future<void> _openPlayback(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('播放'));
  await tester.pumpAndSettle();
}

int _switchCount(WidgetTester tester) => find
    .byWidgetPredicate((widget) => widget is AnimatedAlign)
    .evaluate()
    .length;

void main() {
  // 「第三方环境插件配置」的文案取决于本机是否装过插件：开发机装过就会显示
  // 「已安装」，整套 1.1.9 文案断言随之失败。把探测结果钉死在未安装，让这个
  // 文件不依赖测试机的磁盘状态。
  setUp(() {
    TvBoxHost.debugProbedStatus = const TvBoxStatus(
      phase: TvBoxPhase.notInstalled,
    );
  });
  tearDown(() => TvBoxHost.debugProbedStatus = null);

  testWidgets('外观 → 语言 弹框的选项行按 1.1.9 半粗体', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('语言'));
    await tester.pumpAndSettle();

    expect(find.byKey(LcbChoiceDialog.shellKey), findsOneWidget);
    for (final label in UiLocale.options.map((o) => o.label)) {
      final row = tester.widget<Text>(find.descendant(
        of: find.byKey(LcbChoiceDialog.optionsKey),
        matching: find.text(label),
      ));
      expect(row.style?.fontWeight, FontWeight.w600,
          reason: '语言选项 $label 必须半粗体');
    }
  });

  testWidgets('设置子页再点侧栏「设置」回根列表，不只回标题', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    expect(find.text('轮椅加载动画'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();

    expect(find.text('播放与显示'), findsOneWidget);
    expect(find.text('外观'), findsOneWidget);
    expect(find.text('轮椅加载动画'), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  testWidgets('播放 → 字幕 → 字幕网站三级可达，逐级返回不跳级', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);

    // 入口行被 53a6acb 误删后，这两行在播放页完全消失。
    expect(find.text('字幕'), findsOneWidget);
    await tester.ensureVisible(find.text('字幕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字幕'));
    await tester.pumpAndSettle();

    expect(find.text('默认字幕'), findsOneWidget);
    await tester.ensureVisible(find.text('字幕网站'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字幕网站'));
    await tester.pumpAndSettle();

    expect(find.text('添加字幕网站'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('默认字幕'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('默认倍速'), findsOneWidget);
  });

  testWidgets('播放 → 字幕 → AI 翻译弹框复用共享外壳，保存写回真实配置', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    await tester.ensureVisible(find.text('字幕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字幕'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('AI 翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();

    expect(find.byKey(aiTranslationDialogShellKey), findsOneWidget);
    expect(find.byKey(aiTranslationDialogCloseKey), findsOneWidget);
    expect(find.byKey(aiTranslationDialogConfirmKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(aiTranslationDialogShellKey),
        matching: find.text('取消'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(aiTranslationDialogShellKey),
        matching: find.byType(TextField),
      ),
      findsNWidgets(4),
    );

    final keyField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          (widget.decoration?.labelText ?? '').contains('API Key'),
    );
    await tester.enterText(keyField, 'translation-key');
    await tester.tap(find.byKey(aiTranslationDialogConfirmKey));
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.aiApiKey, 'translation-key');
    expect(find.byKey(aiTranslationDialogShellKey), findsNothing);
  });

  testWidgets('字幕网站 → 添加字幕网站弹框复用共享外壳，保存写入真实配置', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    await tester.ensureVisible(find.text('字幕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字幕'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('字幕网站'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字幕网站'));
    await tester.pumpAndSettle();

    expect(find.text('添加字幕网站'), findsOneWidget);
    await tester.tap(find.text('添加字幕网站'));
    await tester.pumpAndSettle();

    expect(find.byKey(subtitleSiteDialogShellKey), findsOneWidget);
    expect(find.byKey(subtitleSiteDialogCloseKey), findsOneWidget);
    expect(find.byKey(subtitleSiteDialogConfirmKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(subtitleSiteDialogShellKey),
        matching: find.text('取消'),
      ),
      findsNothing,
    );
    final nameField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == '名称',
    );
    final urlField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == '搜索地址',
    );
    await tester.enterText(nameField, '测试站');
    await tester.enterText(urlField, 'https://example.com/api?q={query}');
    await tester.tap(find.byKey(subtitleSiteDialogConfirmKey));
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(
      store.settings.subtitleSites.any((e) => e['name'] == '测试站'),
      isTrue,
    );
    expect(find.byKey(subtitleSiteDialogShellKey), findsNothing);
  });

  testWidgets('数据与存储 → 下载管理说明可达，逐级返回', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    // 根页顶部新增安卓「内容」分组后，数据与存储被推到首屏之外；先滚动
    // 主列表把它带进视口（懒加载列表里未构建的行 ensureVisible 找不到）。
    await tester.scrollUntilVisible(
      find.text('数据与存储'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据与存储'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('下载管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载管理'));
    await tester.pumpAndSettle();

    expect(find.text('还没有下载'), findsOneWidget);
    expect(find.textContaining('逐集复制播放地址'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('清除图片缓存'), findsOneWidget);
  });

  testWidgets('账号管理 → TMDB 子页保存真实 Key，回列表显示已配置', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('账号管理'));
    await tester.pumpAndSettle();

    expect(find.text('资料与网络'), findsOneWidget);
    expect(find.text('影视服务'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);

    await tester.tap(find.text('TMDB'));
    await tester.pumpAndSettle();

    expect(find.text('TMDB 接口地址'), findsOneWidget);
    expect(find.text('API 代理地址（可选）'), findsOneWidget);
    expect(find.text('图片代理地址（可选）'), findsOneWidget);
    expect(find.text('详情元数据刮削'), findsOneWidget);
    expect(find.text('保存并测试'), findsOneWidget);

    final keyField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == 'API Key (v3)',
    );
    await tester.enterText(keyField, 'tmdb-key');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.tmdbApiKey, 'tmdb-key');
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('已配置'), findsOneWidget);
  });

  testWidgets('AI 大模型是完整设置子页，四组与五个弹框入口都在', (tester) async {
    await _pumpApp(tester, height: 2600);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('AI 大模型'));
    await tester.tap(find.text('AI 大模型'));
    await tester.pumpAndSettle();

    // 1.1.9 四个分组标题与全部设置项。
    expect(find.text('大模型'), findsOneWidget);
    expect(find.text('服务商'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.text('集名与标题净化'), findsOneWidget);
    expect(find.text('详情页集名净化'), findsOneWidget);
    expect(find.text('集名乱序自动整理'), findsOneWidget);
    expect(find.text('显示方式'), findsOneWidget);
    expect(find.text('保留资源大小'), findsOneWidget);
    expect(find.text('搜索结果标题净化'), findsOneWidget);
    expect(find.text('资源安全检测'), findsOneWidget);
    expect(find.text('检测 Py 源安全性'), findsOneWidget);
    expect(find.text('字幕翻译'), findsOneWidget);
    expect(find.text('原文语言'), findsOneWidget);
    expect(find.text('翻译成'), findsOneWidget);
    expect(find.text('双语显示'), findsOneWidget);
    expect(find.text('清除 AI 整理缓存'), findsOneWidget);

    // 接口地址 / Key / 模型三个输入框 + 选模型 + 两个按钮。
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.text('选模型'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('保存并测试'), findsOneWidget);

    // 逐字说明，确认不是旧的单行占位。
    expect(find.textContaining('网盘资源常常把剧名乱来乱序审核'), findsOneWidget);
    expect(find.textContaining('代码没变不会重复检测'), findsOneWidget);
    expect(find.textContaining('费用按服务商的计价'), findsOneWidget);
  });

  testWidgets('弹幕开关并入播放设置；弹幕源直达且不重复', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);

    expect(find.text('屏蔽顶部弹幕'), findsOneWidget);
    expect(find.text('屏蔽底部弹幕'), findsOneWidget);
    expect(find.text('弹幕来源'), findsNothing);
    expect(find.text('显示弹幕'), findsNothing);

    await tester.ensureVisible(find.text('弹幕源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('弹幕源'));
    await tester.pumpAndSettle();

    expect(find.text('添加弹幕源'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('屏蔽顶部弹幕'), findsOneWidget);
  });

  testWidgets('关于页没有假子页：说明直接摊在标题下面', (tester) async {
    await _pumpApp(tester, height: 2000);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();

    expect(find.text('匿名启动统计'), findsOneWidget);
    expect(find.text('联系我们'), findsOneWidget);
    expect(find.text('启动时弹出通知'), findsNothing);
    expect(find.text('历史通知'), findsNothing);
    expect(find.text('本版未接入'), findsNothing);
    expect(_switchCount(tester), 0);

    expect(find.text('用户协议'), findsOneWidget);
    expect(find.text('最后更新：2026-12-04'), findsOneWidget);

    // 联系我们走真实加群链接（见 contact_us_test），不打开假子页。
    // 这里不点它，避免测试进程真的拉起浏览器。
    expect(find.text('QQ 群 ${LcbAppInfo.qqGroupNumber} · 点击加群，长按复制群号'),
        findsOneWidget);
  });

  testWidgets('外观页只保留真实开关，假入口不再显示状态文字', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    expect(find.text('本版未接入'), findsNothing);
    // 四个真实开关：「轮椅加载动画」「自适应颜色」「液态玻璃」「隐藏状态栏」。
    expect(_switchCount(tester), 4);
  });

  testWidgets('外观页 11 项与 1.1.9 同序：模式/强调色弹框，背景/我的界面子页', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    for (final title in [
      '外观模式',
      '强调色',
      '自定义背景',
      '语言',
      '字体与字号',
      '轮椅加载动画',
      '自适应颜色',
      '液态玻璃',
      '我的界面',
      '电视模式',
      '隐藏状态栏',
    ]) {
      expect(find.text(title), findsOneWidget, reason: '外观页缺少 $title');
    }
    expect(find.text('自动'), findsOneWidget);
    expect(find.text('未设置'), findsOneWidget);
    expect(find.text('自动（非电视）'), findsOneWidget);
    expect(
      find.text('首页加载时显示轮椅动图，关掉改用普通转圈'),
      findsOneWidget,
    );
    expect(find.text('首页配色跟随顶部推荐封面的主色'), findsOneWidget);
    expect(find.text('播放页底栏、浮层与悬浮按钮使用背景模糊'), findsOneWidget);
    expect(find.text('让首页封面延伸到屏幕顶端'), findsOneWidget);
    expect(_switchCount(tester), 4);

    // 外观模式 / 强调色在 1.1.9 是弹框，不是子页：点开验证弹框选项。
    await tester.tap(find.text('外观模式'));
    await tester.pumpAndSettle();
    for (final label in ['浅色', '深色', '自动']) {
      expect(find.text(label), findsWidgets, reason: '外观模式弹框缺少 $label');
    }
    expect(find.text('外观模式'), findsWidgets);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.text('浅色'), findsNothing, reason: '外观模式弹框已关闭');

    await tester.tap(find.text('强调色'));
    await tester.pumpAndSettle();
    expect(find.text('强调色'), findsWidgets);
    // 16 色 + 1 个带勾默认项；1.1.9 实测色点是 44×44 的圆点，8 列排布。
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.constraints == const BoxConstraints.tightFor(width: 44, height: 44) &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      ),
      findsNWidgets(17),
    );
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    // 电视模式在 1.1.9 也是弹框：自动 / 开启 / 关闭，自动打勾。
    await tester.tap(find.text('电视模式'));
    await tester.pumpAndSettle();
    for (final label in ['自动', '开启', '关闭']) {
      expect(find.text(label), findsWidgets, reason: '电视模式弹框缺少 $label');
    }
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.text('开启'), findsNothing, reason: '电视模式弹框已关闭');

    // 自定义背景 / 我的界面是真正的子页，内容按 1.1.9 形态落地。
    for (final (title, note) in [
      ('自定义背景', '选一张图片垫在整个应用下面'),
      ('我的界面', '追剧'),
    ]) {
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.textContaining(note), findsOneWidget, reason: '$title 子页内容');
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('自适应颜色是真开关，默认关闭，写入设置并持久化', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    expect(store.settings.adaptiveColor, isFalse, reason: '原版默认关闭');
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('自适应颜色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自适应颜色'));
    await tester.pumpAndSettle();

    expect(store.settings.adaptiveColor, isTrue);
    final reloaded = await AppStore.load();
    expect(reloaded.settings.adaptiveColor, isTrue, reason: '开关持久化');
  });

  testWidgets('轮椅加载动画是真开关，写入设置并持久化', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    expect(store.settings.wheelchairLoading, isTrue, reason: '原版默认开');
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('轮椅加载动画'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('轮椅加载动画'));
    await tester.pumpAndSettle();

    expect(store.settings.wheelchairLoading, isFalse);
    final reloaded = await AppStore.load();
    expect(reloaded.settings.wheelchairLoading, isFalse, reason: '开关持久化');
  });

  testWidgets('隐藏状态栏切换写入设置并通知系统 UI 模式', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final applied = <bool>[];
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      LcbApp(
        store: store,
        statusBarApplier: (hide) async => applied.add(hide),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));

    expect(applied, isEmpty);
    expect(statusBarModeFor(true), SystemUiMode.immersiveSticky);
    expect(statusBarModeFor(false), SystemUiMode.edgeToEdge);

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('隐藏状态栏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏状态栏'));
    await tester.pumpAndSettle();

    expect(store.settings.hideStatusBar, isTrue);
    expect(applied, [true]);

    await tester.tap(find.text('隐藏状态栏'));
    await tester.pumpAndSettle();

    expect(store.settings.hideStatusBar, isFalse);
    expect(applied, [true, false]);
  });

  testWidgets('跳过片头片尾从「更多」恢复，开关写回全局设置', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

    for (final label in ['跳过片头片尾', '片头时长', '片尾时长']) {
      await tester.ensureVisible(find.text(label));
      expect(find.text(label), findsOneWidget, reason: '更多分组缺少 $label');
    }
    // 这一行只能批量清除、不展示具体剧目，已从设置页隐藏。
    expect(find.text('本剧单独设置'), findsNothing);
    expect(store.settings.skipIntroOutro, isTrue);

    await tester.ensureVisible(find.text('跳过片头片尾'));
    await tester.tap(find.text('跳过片头片尾'));
    await tester.pumpAndSettle();

    expect(store.settings.skipIntroOutro, isFalse);
    expect(find.text('已关闭'), findsOneWidget);
  });

  testWidgets('跳过片头片尾关闭后，片头/片尾时长禁用并在重开后保留已设值', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

    // 先设好片头 90 秒。
    await tester.ensureVisible(find.text('片头时长'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('片头时长'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(LcbNumberInputDialog.presetKey(2)));
    await tester.pump();
    await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
    await tester.pumpAndSettle();
    expect(store.settings.introSkipMs, 90000);
    expect(find.text('90 秒'), findsOneWidget);

    // 关闭总开关：两行变「未启用」且去掉可点箭头，点击不再弹输入框。
    await tester.ensureVisible(
      find.byKey(const Key('lcb_row_skip_intro_outro')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('跳过片头片尾'));
    await tester.pumpAndSettle();
    expect(store.settings.skipIntroOutro, isFalse);
    expect(find.text('未启用'), findsNWidgets(2));
    expect(find.text('需先开启「跳过片头片尾」'), findsNWidgets(2));
    expect(find.text('90 秒'), findsNothing);
    for (final key in ['lcb_row_skip_intro', 'lcb_row_skip_outro']) {
      expect(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byIcon(CupertinoIcons.chevron_forward),
        ),
        findsNothing,
        reason: '$key 禁用时不应显示可点箭头',
      );
    }
    await tester.ensureVisible(find.text('片头时长'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('片头时长'));
    await tester.pumpAndSettle();
    expect(find.byKey(LcbNumberInputDialog.fieldKey), findsNothing);
    expect(store.settings.introSkipMs, 90000);

    // 重新打开后恢复可设置，之前设的 90 秒仍在。
    await tester.ensureVisible(
      find.byKey(const Key('lcb_row_skip_intro_outro')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('跳过片头片尾'));
    await tester.pumpAndSettle();
    expect(store.settings.skipIntroOutro, isTrue);
    expect(find.text('未启用'), findsNothing);
    expect(find.text('90 秒'), findsOneWidget);
  });

  testWidgets('片头/片尾时长走通用数值弹框，预设保存回全局设置', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.introSkipMs, 0);

    await tester.ensureVisible(find.text('片头时长'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('片头时长'));
    await tester.pumpAndSettle();

    expect(find.byKey(LcbNumberInputDialog.fieldKey), findsOneWidget);
    expect(find.byKey(LcbInputDialog.inputKey), findsNothing);
    expect(find.text('秒'), findsOneWidget);

    // presetKey(2) = 90 秒。
    await tester.tap(find.byKey(LcbNumberInputDialog.presetKey(2)));
    await tester.pump();
    await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
    await tester.pumpAndSettle();

    expect(store.settings.introSkipMs, 90000);
    expect(find.text('片头已设为 90 秒'), findsOneWidget);
  });

  testWidgets('播放页四项假开关不再显示状态值', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);

    expect(find.text('本版未接入'), findsNothing);
    expect(find.text('播放失败自动切换内核'), findsOneWidget);
    // 1.1.9 无明文、无实现的两个不可用占位已从「更多」删除。
    expect(find.text('直播切换样式'), findsNothing);
    expect(find.text('韩国版视频布局'), findsNothing);
    expect(find.text('后台播放'), findsOneWidget);
  });

  testWidgets('外观 → 语言弹窗：七种界面语言可选并持久化', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('语言'));
    await tester.pumpAndSettle();
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.uiLanguage, 'zh');
    expect(store.settings.language, 'zh');

    await tester.tap(find.text('语言'));
    await tester.pumpAndSettle();

    // 标题照原版 Language / 语言；七个选项是界面语言，不是资料语言。
    expect(find.text('Language / 语言'), findsOneWidget);
    // 原版 crop_language_full.png 量的就是标准 558 单选弹框：白卡圆角16、
    // 右上28灰圆关闭、浅灰选项组、紫色勾选。直接走共享组件，不再自拼变体。
    final shell = find.byKey(LcbChoiceDialog.shellKey);
    final dialog = find.byKey(LcbChoiceDialog.optionsKey);
    expect(shell, findsOneWidget);
    expect(tester.getSize(shell).width, 558);
    expect(find.byKey(LcbChoiceDialog.closeKey), findsOneWidget);
    expect(tester.getSize(find.byKey(LcbChoiceDialog.closeKey)),
        const Size(28, 28));
    expect(dialog, findsOneWidget);
    final optionsBox = tester.widget<Container>(dialog).decoration
        as BoxDecoration;
    expect(optionsBox.color, const Color(0xFFF6F6F8));
    expect(optionsBox.borderRadius, BorderRadius.circular(16));
    expect(
      find.descendant(
        of: dialog,
        matching: find.byWidgetPredicate(
          (w) => w is Icon && w.color == const Color(0xFF9186C2),
        ),
      ),
      findsOneWidget,
    );
    for (final label in [
      '简体中文',
      '繁體中文',
      'English',
      '日本語',
      'Español',
      'Italiano',
      'Русский',
    ]) {
      expect(find.descendant(of: dialog, matching: find.text(label)),
          findsOneWidget);
    }
    expect(
      find.descendant(of: dialog, matching: find.text('简体中文（中国大陆）')),
      findsNothing,
    );
    expect(find.text('简体中文（中国大陆）'), findsNothing);
    expect(find.text('跟随系统'), findsNothing);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(store.settings.uiLanguage, 'en');
    // 界面语言与资料语言互不干扰。
    expect(store.settings.language, 'zh');
  });

  testWidgets('账号管理 → 资料语言 / 地区：取资料语言仍可切繁体', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('账号管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TMDB'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('资料语言 / 地区'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('资料语言 / 地区'));
    await tester.pumpAndSettle();

    expect(find.textContaining('搜索匹配仍按简体中文'), findsOneWidget);

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.language, 'zh');

    await tester.tap(find.text('资料语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('繁体中文'));
    await tester.pumpAndSettle();

    expect(store.settings.language, 'zh-TW');
    expect(store.settings.uiLanguage, 'zh');
    expect(find.textContaining('新打开的页面按新语言取资料'), findsWidgets);
  });

  testWidgets('外观 → 字体与字号：单页滑块、字形占位与 + 导入对齐 1.1.9', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('字体与字号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字体与字号'));
    await tester.pumpAndSettle();

    expect(find.text('字号'), findsOneWidget);
    expect(
      find.text('永和九年，岁在癸丑。The quick brown fox 0123456789'),
      findsOneWidget,
    );
    expect(find.text('当前 100%'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget, reason: '页头 + 是原版导入入口');

    expect(find.text('字形'), findsOneWidget);
    for (final label in ['普通', '粗体', '斜体']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('默认'), findsOneWidget);
    expect(find.textContaining('字形切换在本版未接入'), findsOneWidget);

    expect(find.text('系统默认'), findsOneWidget);
    expect(find.text('导入字体文件'), findsOneWidget);
    expect(find.textContaining('点右上角 + 导入'), findsOneWidget);
    expect(find.textContaining('没有的字'), findsOneWidget);
    expect(find.textContaining('不进备份'), findsOneWidget);

    // 滑块回调真实写入设置，预览数字同步变化。
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(1.2);
    await tester.pumpAndSettle();
    expect(find.text('当前 120%'), findsOneWidget);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.fontScale, 1.2);
  });

  testWidgets('1.1.9 设置文案：TV友好功能与第三方环境插件配置可达', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('TV友好功能'));
    await tester.pumpAndSettle();
    expect(find.text('TV友好功能'), findsOneWidget);
    await tester.tap(find.text('TV友好功能'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('扫码输入、扫码控制、同步配置与网页端依赖网关服务'),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('第三方环境插件配置'));
    await tester.pumpAndSettle();
    expect(find.text('未安装'), findsOneWidget);
    await tester.tap(find.text('第三方环境插件配置'));
    await tester.pumpAndSettle();
    // 1.1.9 第一页：一行入口 + 原版说明，未安装是真实状态。
    expect(find.text('TVBox 兼容环境'), findsOneWidget);
    expect(
      find.text('jar / JS 站点与扫码登录，环境插件单独安装'),
      findsOneWidget,
    );
    expect(
      find.text('TVBox 环境插件单独下载，从文件安装一次，软件更新后继续复用。'),
      findsOneWidget,
    );
    expect(find.text('未安装'), findsOneWidget);

    await tester.tap(find.text('TVBox 兼容环境'));
    await tester.pumpAndSettle();
    // 未安装时只留安装入口：自动启动、状态、开窗、停止都是点了只会报错的
    // 死操作，组件整行隐藏——文案断言跟着这个事实走。
    expect(find.text('TVBox 环境插件'), findsOneWidget);
    expect(find.text('从文件安装环境插件'), findsOneWidget);
    expect(find.text('自动启动 TVBox 兼容环境'), findsNothing);
    expect(find.text('兼容环境状态'), findsNothing);
    expect(find.text('打开源配置窗口'), findsNothing);
    expect(find.text('停止 TVBox 兼容环境'), findsNothing);
    expect(find.textContaining('环境插件与主程序分开提供'), findsOneWidget);
    expect(find.text('已安装'), findsNothing);
    expect(find.text('运行中'), findsNothing);
  });

  testWidgets('1.1.9 设置文案：装好插件后详情页给出全部操作行', (tester) async {
    TvBoxHost.debugProbedStatus = const TvBoxStatus(phase: TvBoxPhase.installed);
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('第三方环境插件配置'));
    await tester.pumpAndSettle();
    expect(find.text('已安装'), findsOneWidget);
    await tester.tap(find.text('第三方环境插件配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TVBox 兼容环境'));
    await tester.pumpAndSettle();

    expect(find.text('TVBox 环境插件'), findsOneWidget);
    expect(find.text('从文件安装环境插件'), findsOneWidget);
    expect(find.text('自动启动 TVBox 兼容环境'), findsOneWidget);
    expect(find.text('兼容环境状态'), findsOneWidget);
    expect(find.text('打开源配置窗口'), findsOneWidget);
    expect(find.text('卸载环境插件'), findsOneWidget);
    expect(find.textContaining('环境插件与主程序分开提供'), findsOneWidget);
    expect(find.textContaining('源自带的原生配置、扫码登录'), findsOneWidget);
    // 装好但没启动：没有可选可停的东西，不摆死操作。
    expect(find.text('未安装'), findsNothing);
    expect(find.text('停止 TVBox 兼容环境'), findsNothing);
    expect(find.text('运行中'), findsNothing);
  });

  testWidgets('硬解兼容模式收进内核设置，空态给出清除重试说明', (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);

    await tester.ensureVisible(find.text('内核设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('内核设置'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('硬解兼容模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('硬解兼容模式'));
    await tester.pumpAndSettle();

    expect(find.textContaining('这些视频用直出硬解时应用异常退出过'), findsOneWidget);
    expect(find.textContaining('清除记录后会再用直出硬解试一次'), findsOneWidget);
    expect(find.text('当前没有这类视频。'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('画面直出'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('默认倍速'), findsOneWidget);
  });

  testWidgets('首页与导航 5 项与 1.1.9 同序：导航栏进子页，布局/字数是弹框', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页与导航'));
    await tester.pumpAndSettle();

    for (final title in [
      '导航栏',
      '首页布局',
      '首页平台字数限制',
      '首页轮播海报',
      '第二媒体界面',
    ]) {
      expect(find.text(title), findsOneWidget, reason: '首页与导航缺少 $title');
    }
    expect(find.text('入口排序、显示哪些、底栏行为'), findsOneWidget);
    expect(find.text('4 个入口'), findsOneWidget);
    expect(find.text('设置分类、资源和平台入口'), findsOneWidget);
    expect(find.text('首页顶部中间按钮最多显示的文本数'), findsOneWidget);
    expect(find.text('10 字'), findsOneWidget);
    expect(find.text('关闭后首页直接展示内容分区'), findsOneWidget);
    expect(
      find.text('按住底栏“媒体”往上滑动切换，或在首页往右滑'),
      findsOneWidget,
    );
    expect(_switchCount(tester), 2);

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

    // 第二媒体界面是开关，默认开，切换后写入设置并持久化。
    expect(store.settings.secondHome, isTrue);
    await tester.tap(find.text('第二媒体界面'));
    await tester.pumpAndSettle();
    expect(store.settings.secondHome, isFalse);
    expect((await AppStore.load()).settings.secondHome, isFalse);

    // 导航栏是子页：居中说明 + 底栏行为 + 四个入口（开关 + 把手）。
    await tester.tap(find.text('导航栏'));
    await tester.pumpAndSettle();
    expect(find.textContaining('拖动右侧的把手调整顺序'), findsOneWidget);
    expect(find.text('始终显示'), findsOneWidget);
    expect(find.text('媒体'), findsOneWidget);
    expect(_switchCount(tester), 4);
    expect(find.byIcon(Icons.menu), findsNWidgets(4));

    // 底栏行为是弹框，三选项照 1.1.9，当前值打勾。
    await tester.tap(find.text('底栏行为'));
    await tester.pumpAndSettle();
    for (final label in [
      '始终显示',
      '滚动折叠（上滑时收成一个按钮，搜索保留）',
      '滚动隐藏（上滑时整个底栏藏起来）',
    ]) {
      expect(find.text(label), findsWidgets, reason: '底栏行为弹框缺少 $label');
    }
    await tester.tap(find.text('滚动折叠（上滑时收成一个按钮，搜索保留）'));
    await tester.pumpAndSettle();
    expect(store.settings.navBehavior, 'fold');
    expect(find.text('滚动折叠'), findsOneWidget);

    // 入口行开关保存选择；显隐与排序尚未接入，只断言真实的持久化状态。
    await tester.tap(find.text('媒体'));
    await tester.pumpAndSettle();
    expect(store.settings.extra['navEntryMedia'], isFalse);
    expect((await AppStore.load()).settings.extra['navEntryMedia'], isFalse);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('首页轮播海报'), findsOneWidget);
  });

  testWidgets('组件页按 1.1.9 摆行：仓库占位、地址弹框、新建子页', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('组件'));
    await tester.tap(find.text('组件'));
    await tester.pumpAndSettle();

    for (final label in [
      '组件仓库',
      '豆瓣',
      'TMDB',
      'Bangumi 番组计划',
      '蜜柑计划',
      '导入',
      '从地址导入',
      '从本地文件导入',
      '自定义页面',
      '新建页面',
    ]) {
      expect(find.text(label), findsWidgets, reason: '组件页缺少 $label');
    }
    expect(find.text('v1.0.0 · 16 个数据源 · 内置'), findsOneWidget);
    expect(find.text('v1.0.0 · 8 个数据源 · 内置'), findsOneWidget);
    expect(find.text('v1.0.0 · 5 个数据源 · 内置'), findsOneWidget);
    expect(find.text('v1.0.0 · 4 个数据源 · 内置'), findsOneWidget);
    expect(
      find.text(
        '兼容 CapyPlayer / Forward 组件（WidgetMetadata + 数据源函数）。'
        '组件运行在沙箱里，但仍能访问网络，请只安装可信来源的组件。',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        '页面由一个个组件区域组成，在首页左上角换源弹窗的“自定义组件”分组里切换。',
      ),
      findsOneWidget,
    );

    // 组件仓库本版没有接入：行按原版摆出，点选只给诚实说明，不做假详情。
    await tester.tap(find.text('豆瓣'));
    await tester.pumpAndSettle();
    expect(find.text('组件仓库尚未接入，暂不能查看内部数据源'), findsOneWidget);

    // 地址导入是弹框，不是子页；走与其它设置弹框一致的 LcbDialogShell。
    await tester.tap(find.text('从地址导入'));
    await tester.pumpAndSettle();
    expect(find.byKey(widgetAddressDialogShellKey), findsOneWidget);
    expect(find.text('安装'), findsOneWidget);
    expect(
      find.text(
        '填写组件脚本（.js / .rex）的地址，也可以是列出多个组件地址的 JSON 仓库索引。'
        'REXENC 模块会提交到 Rex 解密服务自动处理。只安装来源可信的组件：组件可以访问网络。',
      ),
      findsOneWidget,
    );
    final addrShell = tester.getRect(find.byKey(widgetAddressDialogShellKey));
    final addrClose = tester.getRect(find.byKey(widgetAddressDialogCloseKey));
    expect(addrShell.width, 558);
    expect(addrShell.right - addrClose.right, lessThan(24));
    await tester.tap(find.byKey(widgetAddressDialogCloseKey));
    await tester.pumpAndSettle();
    expect(find.byKey(widgetAddressDialogShellKey), findsNothing);

    // 新建页面是设置子页，右上 ✓ 保存。
    await tester.tap(find.text('新建页面'));
    await tester.pumpAndSettle();
    expect(find.text('0 个组件'), findsOneWidget);
    expect(find.text('页面外观'), findsOneWidget);
    expect(find.text('启用轮播图'), findsOneWidget);
    expect(
      find.text(
        '点下方 + 新增组件区域：先选展示方式，再选数据来自哪个组件仓库、TMDB 或资源的分类。',
      ),
      findsOneWidget,
    );
  });

  testWidgets('搜索与输入 3 项与 1.1.9 同序：布局/聚合是弹框，键盘占位', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索与输入'));
    await tester.pumpAndSettle();

    for (final title in ['平台列表布局', '聚合搜索', '遥控器键盘']) {
      expect(find.text(title), findsOneWidget, reason: '搜索与输入缺少 $title');
    }
    // 分组标题与副标题逐字对齐原版截图。
    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('输入'), findsOneWidget);
    expect(find.text('搜索结果按平台分组时的展示方式'), findsOneWidget);
    expect(find.text('当前资源是所选类型时，同时搜索该类型的全部资源'), findsOneWidget);
    expect(find.textContaining('开启后，点输入框会弹出应用自带的键盘'), findsOneWidget);
    expect(find.text('顶部横排'), findsOneWidget);
    expect(find.text('关闭'), findsNWidgets(2));

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.platformListLayout, 'preset2');
    expect(store.settings.aggregateSearchMode, 'off');

    // 平台列表布局是弹框，选左侧竖排后右侧值与设置同步。
    await tester.tap(find.text('平台列表布局'));
    await tester.pumpAndSettle();
    expect(find.text('左侧竖排'), findsOneWidget);
    await tester.tap(find.text('左侧竖排'));
    await tester.pumpAndSettle();
    expect(store.settings.platformListLayout, 'single');
    expect((await AppStore.load()).settings.platformListLayout, 'single');
    expect(find.text('左侧竖排'), findsOneWidget);

    // 聚合搜索是三态弹框：Emby / TVBox-Py 两项带原版副标题与底部说明。
    await tester.tap(find.text('聚合搜索'));
    await tester.pumpAndSettle();
    expect(find.text('当前资源是 Emby 时，同时搜索全部 Emby 服务器'), findsOneWidget);
    expect(find.text('当前资源是 TVBox/Py 时，同时搜索全部 TVBox/Py 资源'), findsOneWidget);
    expect(find.textContaining('只聚合与当前资源同一类的资源'), findsOneWidget);
    await tester.tap(find.text('TVBox / Py'));
    await tester.pumpAndSettle();
    expect(store.settings.aggregateSearchMode, 'tvbox');
    expect((await AppStore.load()).settings.aggregateSearchMode, 'tvbox');
    expect(find.text('TVBox / Py'), findsOneWidget);

    // 遥控器键盘三选一形态；应用内键盘未接入，选非关闭项给诚实 toast 且不写值。
    await tester.tap(find.text('遥控器键盘'));
    await tester.pumpAndSettle();
    for (final label in ['关闭（用系统输入法）', '全键盘', '九宫格']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('九宫格'));
    await tester.pumpAndSettle();
    expect(find.textContaining('尚未接入'), findsWidgets);
    expect(store.settings.extra.containsKey('remoteKeyboard'), isFalse);
  });

  testWidgets('旧版 bool 聚合搜索配置迁移为三态、不丢设置', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings':
          '{"aggregateSearch":true,"platformListLayout":"single"}',
    });
    final store = await AppStore.load();
    expect(store.settings.aggregateSearchMode, 'tvbox');
    expect(store.settings.platformListLayout, 'single');
    // 新键写入后优先于旧键。
    expect(
      store.settings.copyWith(aggregateSearchMode: 'emby').aggregateSearchMode,
      'emby',
    );
  });

  testWidgets('播放页三分组与 1.1.9 同序，文案与开关/弹框形态对齐', (
    tester,
  ) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

    // 分组标题：播放内核 / 播放设置 / 电脑快捷键 / 更多。
    expect(find.text('播放内核'), findsOneWidget);
    expect(find.text('播放设置'), findsOneWidget);
    expect(find.text('电脑快捷键'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);

    // 播放内核组逐行文案（原版副标题一字不差）。
    for (final label in [
      '默认内核',
      '默认解码',
      '内核设置',
      '播放失败自动切换内核',
      '播放失败自动换线路',
      '去除 m3u8 插播广告',
      '播放页按钮样式',
      '播放页按钮布局',
      '浏览器 UA',
      '后台播放',
      '视频走系统代理',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '播放内核缺少 $label');
    }
    expect(
      find.text('各内核的缓冲、磁盘缓存、渲染器、播放日志'),
      findsOneWidget,
    );
    expect(find.text('系统没有开代理'), findsOneWidget);

    // 播放设置组关键行与副标题。
    for (final label in [
      '播放手势位置',
      '上下滑动换集',
      '双指滑动换集',
      '弹幕源',
      '默认显示弹幕',
      '屏蔽顶部弹幕',
      '屏蔽底部弹幕',
      '默认倍速',
      '长按倍速',
      '优先字幕',
      '短剧预载',
      '预载时长上限',
      '清理短剧预载缓存',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '播放设置缺少 $label');
    }
    // 电脑快捷键两行。
    expect(find.text('老板键'), findsOneWidget);
    expect(find.text('摸鱼小窗快捷键'), findsOneWidget);
    // 「上下滑动换集」「双指滑动换集」是真实开关（后者依赖前者开启才可操作）。
    for (final key in [
      'lcb_row_vertical_episode_switch',
      'lcb_row_two_finger_episode_switch',
    ]) {
      expect(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byWidgetPredicate(
            (w) => w is AnimatedContainer &&
                w.constraints?.maxWidth == 50 &&
                w.constraints?.maxHeight == 30,
          ),
        ),
        findsOneWidget,
        reason: '$key 应是一枚占位开关',
      );
    }
    // 「自定义 mpv.conf」「硬解兼容模式」已搬进内核设置子页，播放主列表不重复。
    expect(find.text('自定义 mpv.conf'), findsNothing);
    expect(find.text('硬解兼容模式'), findsNothing);
    // 两条原版说明。
    expect(find.textContaining('每次打开视频、换集都从默认内核开始'), findsOneWidget);
    expect(find.textContaining('按键按键盘上的位置识别'), findsOneWidget);

    // 真开关默认与切换：去除 m3u8 插播广告默认开，点整行写入设置。
    expect(store.settings.m3u8AdFilter, isTrue);
    await tester.tap(find.text('去除 m3u8 插播广告'));
    await tester.pumpAndSettle();
    expect(store.settings.m3u8AdFilter, isFalse);
  });

  testWidgets('播放页按钮布局是子页：清单与播放页真实按钮一致，恢复默认写回设置', (
    tester,
  ) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    await tester.ensureVisible(find.text('播放页按钮布局'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放页按钮布局'));
    await tester.pumpAndSettle();

    // 原版是子页，标题右侧是文字动作「恢复默认」，不是图标按钮。
    expect(find.text('播放页按钮布局'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-inline-action')), findsOneWidget);
    expect(find.text('恢复默认'), findsOneWidget);

    for (final text in [
      '顶上一排',
      '横屏在标题右边；竖屏在标题下面另起一行',
      '底下一排',
      '进度条下面；竖屏放不下会自动换行',
      '不显示',
      '拖到这里的按钮不出现在播放页',
    ]) {
      expect(find.text(text), findsOneWidget, reason: '按钮布局缺少 $text');
    }

    final top = ['内核', '硬解 / 软解', '片头', '跳过片头片尾', '片尾', '评论', 'AI 诊断'];
    final bottom = [
      '倍速',
      '字幕',
      '比例',
      '画面',
      '信息',
      '投屏',
      '选集',
      '画中画',
      '音量',
      '全屏',
    ];
    // 截图默认收在「不显示」里。
    final hidden = ['截图'];
    for (final label in [...top, ...bottom, ...hidden]) {
      expect(
        find.byKey(Key('lcb_player_button_$label')),
        findsOneWidget,
        reason: '按钮布局缺少 $label',
      );
    }
    double yOf(String label) => tester.getTopLeft(
      find.byKey(Key('lcb_player_button_$label')),
    ).dy;
    for (var i = 1; i < top.length; i++) {
      expect(yOf(top[i]), greaterThan(yOf(top[i - 1])));
    }
    for (var i = 1; i < bottom.length; i++) {
      expect(yOf(bottom[i]), greaterThan(yOf(bottom[i - 1])));
    }
    expect(yOf(bottom.first), greaterThan(yOf(top.last)));
    expect(yOf(hidden.first), greaterThan(yOf(bottom.last)));
    // 右侧是拖拽把手，不是「还有下一页」的箭头。
    expect(
      find.byIcon(Icons.menu),
      findsNWidgets(top.length + bottom.length + hidden.length),
    );
    expect(find.byIcon(CupertinoIcons.chevron_forward), findsNothing);

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    expect(store.settings.playerButtonLayout.isDefault, isTrue);

    // 先改一次布局，再从页头恢复默认：确认后真写回默认并提示。
    await store.updatePlayerButtonLayout(
      PlayerButtonLayout.normalized(
        top: const ['comments', 'kernel', 'decoder', 'intro', 'skip', 'diagnose'],
        bottom: const [
          'rate',
          'subtitle',
          'aspect',
          'picture',
          'info',
          'cast',
          'episodes',
          'mini',
          'shot',
          'fullscreen',
        ],
        hidden: const ['outro'],
      ),
    );
    await tester.pumpAndSettle();
    expect(store.settings.playerButtonLayout.hidden, ['outro']);

    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认布局？'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(LcbDialogShell),
        matching: find.text('恢复默认'),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.settings.playerButtonLayout.isDefault, isTrue);
    expect(find.text('已恢复默认布局'), findsOneWidget);
    expect(find.byKey(const Key('lcb_player_button_片尾')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('播放设置'), findsOneWidget);
  });

  testWidgets('播放页按钮布局：拖动把手真切顺序，拖进不显示隐藏，还能拖回顶栏', (
    tester,
  ) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    await tester.ensureVisible(find.text('播放页按钮布局'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放页按钮布局'));
    await tester.pumpAndSettle();

    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;
    double yOf(String label) => tester.getTopLeft(
      find.byKey(Key('lcb_player_button_$label')),
    ).dy;
    Finder handleOf(String label) => find.descendant(
      of: find.byKey(Key('lcb_player_button_$label')),
      matching: find.byIcon(Icons.menu),
    );

    Future<void> dragHandleTo(String label, Offset target) async {
      final gesture = await tester.startGesture(
        tester.getCenter(handleOf(label)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveTo(target);
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    // 1) 把「倍速」拖到「字幕」下半部 → 底栏前两项变成 字幕、倍速。
    final subtitleRect = tester.getRect(find.byKey(const Key('lcb_player_button_字幕')));
    await dragHandleTo(
      '倍速',
      Offset(subtitleRect.center.dx, subtitleRect.bottom - 6),
    );
    expect(
      store.settings.playerButtonLayout.bottom.take(3).toList(),
      ['subtitle', 'rate', 'aspect'],
    );
    expect(yOf('字幕'), lessThan(yOf('倍速')));

    // 2) 把「评论」拖到「不显示」里截图那一行的下半部 → 顶栏拿掉，排在截图后面。
    final shotRect = tester.getRect(
      find.byKey(const Key('lcb_player_button_截图')),
    );
    await dragHandleTo(
      '评论',
      Offset(shotRect.center.dx, shotRect.bottom - 8),
    );
    expect(store.settings.playerButtonLayout.hidden, ['shot', 'comments']);
    expect(store.settings.playerButtonLayout.top.contains('comments'), isFalse);

    // 3) 从「不显示」拖回顶栏「片尾」上半部 → 恢复到片尾前面，截图仍留在隐藏区。
    final outroRect = tester.getRect(find.byKey(const Key('lcb_player_button_片尾')));
    await dragHandleTo(
      '评论',
      Offset(outroRect.center.dx, outroRect.top + 8),
    );
    final top = store.settings.playerButtonLayout.top;
    expect(top.indexOf('comments'), top.indexOf('outro') - 1);
    expect(store.settings.playerButtonLayout.hidden, ['shot']);
    expect(yOf('评论'), lessThan(yOf('片尾')));
  });

  testWidgets('播放页解码/按钮样式/倍速等是单选弹框且写回真实设置', (
    tester,
  ) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    final store = tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

    // 默认解码弹框：标题「默认解码方式」，软件解码真写入。
    await tester.tap(find.text('默认解码'));
    await tester.pumpAndSettle();
    expect(find.text('默认解码方式'), findsOneWidget);
    expect(find.text('软件解码'), findsOneWidget);
    await tester.tap(find.text('软件解码'));
    await tester.pumpAndSettle();
    expect(store.settings.decoderMode, 'software');

    // 播放页按钮样式弹框：文字真写入。
    await tester.tap(find.text('播放页按钮样式'));
    await tester.pumpAndSettle();
    expect(find.text('文字'), findsOneWidget);
    await tester.tap(find.text('文字'));
    await tester.pumpAndSettle();
    expect(store.settings.playerButtons, 'text');

    // 优先字幕弹框：原版八项、真写字幕轨偏好。
    await tester.tap(find.text('优先字幕'));
    await tester.pumpAndSettle();
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    for (final label in [
      '跟随片源',
      '简体中文',
      '繁體中文',
      '中文（简繁皆可）',
      'English',
      '日本語',
      '한국어',
      '关闭字幕',
    ]) {
      expect(
        find.descendant(of: dialog, matching: find.text(label)),
        findsOneWidget,
        reason: '字幕弹框缺少 $label',
      );
    }
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('日本語')),
    );
    await tester.pumpAndSettle();
    expect(store.settings.subtitlePref, 'ja');
  });

  testWidgets('播放页说明文字自适应内容区宽度，不被写死的 760 卡住换行',
      (tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);

    final note = find.text(
      '每次打开视频、换集都从默认内核开始。播放页临时选的内核只对当前播放有效；'
      '自动切换只在打开失败时按 MPV → ExoPlayer → MDK 依次尝试这一集。',
    );
    expect(note, findsOneWidget);
    await tester.ensureVisible(note);
    await tester.pumpAndSettle();

    // 1920 宽窗口内容区远大于 760：说明文字应铺满可用宽度。
    // 旧实现写死 maxWidth=760，末尾几个字被挤到第二行，右侧却留大片空白。
    expect(tester.getSize(note).width, greaterThan(760));
  });

  Future<void> openKernelSettings(WidgetTester tester) async {
    await _pumpApp(tester, height: 2600);
    await _openPlayback(tester);
    await tester.ensureVisible(find.text('内核设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('内核设置'));
    await tester.pumpAndSettle();
  }

  testWidgets('内核设置是子页：电脑/MPV/MDK 三组与逐行文案对齐', (tester) async {
    await openKernelSettings(tester);

    expect(find.text('内核设置'), findsOneWidget);
    for (final label in [
      '改动对之后打开的视频生效，正在播放的需要重新打开。',
      '电脑',
      '画面直出',
      '硬解兼容模式',
      'MPV',
      '最大缓冲大小',
      '最大缓冲时长',
      '视频渲染器',
      '自定义 mpv.conf',
      '播放日志',
      '导出播放日志',
      'MDK',
    ]) {
      expect(find.text(label), findsWidgets, reason: '内核设置缺少 $label');
    }
    // 原来是弹框，现在整页都是子页内容，不该再有一个 Dialog。
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('内核设置：画面直出是关闭态占位开关，点击只提示不伪装开启',
      (tester) async {
    await openKernelSettings(tester);

    final title = find.text('画面直出');
    expect(title, findsOneWidget);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();

    // 这一行右侧是 50×30 的自绘开关（不是原来的点击箭头）。
    final row = find.ancestor(
      of: title,
      matching: find.byWidgetPredicate(
        (w) => w is Row && w.children.any((c) => c is Expanded),
      ),
    );
    final offSwitch = find.descendant(
      of: row,
      matching: find.byWidgetPredicate(
        (w) => w is AnimatedContainer &&
            w.constraints?.maxWidth == 50 &&
            w.constraints?.maxHeight == 30,
      ),
    );
    expect(offSwitch, findsOneWidget, reason: '画面直出应是一枚开关');

    // 点击占位开关：弹提示，但开关保持关闭，绝不伪装成已开启。
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.textContaining('画面直出尚未接入'), findsWidgets);
    final stillOff = find.descendant(
      of: row,
      matching: find.byWidgetPredicate(
        (w) => w is AnimatedContainer &&
            w.constraints?.maxWidth == 50 &&
            w.constraints?.maxHeight == 30,
      ),
    );
    expect(stillOff, findsOneWidget);
  });

  testWidgets('内核设置：缓冲大小/时长滑块写真设置，渲染器单选诚实提示',
      (tester) async {
    await openKernelSettings(tester);

    // 缓冲大小：拉到 1000 MB 终点并保存。
    await tester.ensureVisible(find.text('最大缓冲大小').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('最大缓冲大小').first);
    await tester.pumpAndSettle();
    expect(find.text('最大缓冲大小'), findsWidgets);
    expect(find.text('50 MB'), findsOneWidget);
    expect(find.text('1000 MB'), findsOneWidget);
    expect(
      find.text('缓冲占用的是内存。内存小的设备（电视盒子等）设得太大可能被系统杀掉后台。'),
      findsOneWidget,
    );
    final slider = find.byKey(const Key('lcb_slider_dialog_slider'));
    final box = tester.getRect(slider);
    // CupertinoSlider 走横向拖动（原版交互），且只从圆钮命中；从 400 MB
    // 对应的圆钮位置向右拖，把缓冲大小拉高。
    const fraction = (400 - 50) / (1000 - 50);
    final thumb = Offset(
      box.left + 22 + fraction * (box.width - 44),
      box.center.dy,
    );
    await tester.dragFrom(thumb, Offset(box.width * 0.3, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lcb_slider_dialog_confirm')));
    await tester.pumpAndSettle();
    expect((await AppStore.load()).settings.mpvMaxBufferMB, greaterThan(400));

    // 缓冲时长：确认写回。
    await tester.ensureVisible(find.text('最大缓冲时长').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('最大缓冲时长').first);
    await tester.pumpAndSettle();
    expect(find.text('缓冲大小和缓冲时长先到哪个就停在哪个。'), findsOneWidget);
    await tester.tap(find.byKey(const Key('lcb_slider_dialog_confirm')));
    await tester.pumpAndSettle();
    expect((await AppStore.load()).settings.mpvMaxBufferSeconds, greaterThanOrEqualTo(10));

    // 渲染器：gpu-next 选中写偏好，并提示 libmpv 未编入。
    await tester.ensureVisible(find.text('视频渲染器'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('视频渲染器'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('gpu-next'));
    await tester.pumpAndSettle();
    expect((await AppStore.load()).settings.mpvRenderer, 'gpu-next');
    expect(find.textContaining('没有编入 gpu-next'), findsOneWidget);
  });

  testWidgets('内核设置：mpv.conf 多行弹框与播放日志动作弹框', (tester) async {
    await openKernelSettings(tester);

    await tester.ensureVisible(find.text('自定义 mpv.conf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义 mpv.conf'));
    await tester.pumpAndSettle();
    expect(find.textContaining('一行一个，写法同 mpv.conf'), findsOneWidget);
    expect(find.byKey(const Key('lcb_text_area_dialog_field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('lcb_text_area_dialog_field')),
      'hwdec=no',
    );
    await tester.tap(find.byKey(const Key('lcb_text_area_dialog_confirm')));
    await tester.pumpAndSettle();
    expect((await AppStore.load()).settings.mpvConfig, 'hwdec=no');

    await tester.ensureVisible(find.text('导出播放日志').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出播放日志').first);
    await tester.pumpAndSettle();
    expect(find.text('MPV 播放日志'), findsOneWidget);
    expect(find.text('导出全部日志（zip）'), findsOneWidget);
    expect(find.text('清空日志'), findsOneWidget);
  });
}
