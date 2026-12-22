// 深色模式下弹框必须整体翻暗：外壳底色深、标题/正文亮，不能再出现
// 白底配白字导致文字看不清。回归：外壳与六个共享弹框曾写死浅色字面量，
// 外观模式接入深色后文字颜色跟主题变亮，却仍落在白底上。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/services/app_update.dart';
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/confirm_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/input_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/notice_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/release_notes.dart';
import 'package:lai_cui_ba/ui/widgets/update_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/user_agreement_content.dart';

void main() {
  setUp(() => LcbColors.applyTheme());
  tearDown(() => LcbColors.applyTheme());

  test('弹框 token 浅色逐字节保持原硬编码值，零回归', () {
    LcbColors.applyTheme(themeMode: 'light');
    expect(LcbColors.dialogSurface, const Color(0xFFFFFFFF));
    expect(LcbColors.dialogTitle, const Color(0xFF1D1D1F));
    expect(LcbColors.dialogGroup, const Color(0xFFF6F6F8));
    expect(LcbColors.dialogDivider, const Color(0xFFEDEDF0));
    expect(LcbColors.dialogQuiet, const Color(0xFF6E6E73));
    expect(LcbColors.dialogField, const Color(0xFFEFEFF2));
    expect(LcbColors.dialogFieldText, const Color(0xFF3A3A3C));
    // Secondary labels/hints and card chrome sampled from the original pages.
    expect(LcbColors.accentTint, const Color(0xFFEFEAF8));
    expect(LcbColors.quietLabel, const Color(0xFF8E8E93));
    expect(LcbColors.fieldHint, const Color(0xFF98989D));
    expect(LcbColors.subtleLabel, const Color(0xFF8A8A8F));
    expect(LcbColors.inputPlaceholder, const Color(0xFFA9A9AE));
    expect(LcbColors.controlBorder, const Color(0xFFC7C7CC));
    expect(LcbColors.altFieldFill, const Color(0xFFF2F2F7));
    // Detail page category chips, bottom sheets and cancel buttons.
    expect(LcbColors.categoryChip, const Color(0xFFF2F2F2));
    expect(LcbColors.sheetSurface, const Color(0xFFE8E8E9));
    expect(LcbColors.cancelFill, const Color(0xFFECECED));
    // 演员头像线条：浅色深灰（画在浅灰 card 圆上），深色白。
    expect(LcbColors.castAvatarIcon, const Color(0xFF676769));
    // 选集强调紫：原版深浅主题都用 #9186C2，胶囊选中底与集数选中字同紫。
    expect(LcbColors.episodeAccent, const Color(0xFF9186C2));
  });

  test('演员头像圆底跟随主题 card，线条浅深灰/深白精确对齐原版', () {
    LcbColors.applyTheme(themeMode: 'light');
    expect(LcbColors.card, const Color(0xFFF6F6F8));
    expect(LcbColors.castAvatarIcon, const Color(0xFF676769));
    expect(
      LcbColors.card.computeLuminance(),
      greaterThan(LcbColors.castAvatarIcon.computeLuminance()),
      reason: '浅色下深灰人形要画在浅灰圆底上',
    );
    LcbColors.applyTheme(themeMode: 'dark');
    expect(LcbColors.card, const Color(0xFF2C2C2E));
    expect(LcbColors.castAvatarIcon, const Color(0xFFFFFFFF));
    expect(
      LcbColors.castAvatarIcon.computeLuminance(),
      greaterThan(LcbColors.card.computeLuminance()),
      reason: '深色下白色人形要画在深色圆底上',
    );
  });

  test('选集高亮：强调紫两主题都是 #9186C2，集数选中底浅紫深紫精确对齐原版', () {
    LcbColors.applyTheme(themeMode: 'light');
    expect(LcbColors.episodeAccent, const Color(0xFF9186C2));
    expect(LcbColors.episodePillSelected, const Color(0xFFEDEBF5));
    LcbColors.applyTheme(themeMode: 'dark');
    // 深色不调亮成 #B0A6D9，仍锁原版 #9186C2，胶囊/集数高亮才对齐。
    expect(LcbColors.episodeAccent, const Color(0xFF9186C2));
    expect(LcbColors.episodePillSelected, const Color(0xFF2E2C38));
  });

  test('深色弹框 token 底色暗、文字亮，对比度可读', () {
    LcbColors.applyTheme(themeMode: 'dark');
    expect(LcbColors.dialogSurface.computeLuminance(), lessThan(0.1));
    expect(LcbColors.dialogTitle.computeLuminance(), greaterThan(0.7));
    expect(LcbColors.dialogGroup.computeLuminance(), lessThan(0.1));
    expect(LcbColors.dialogQuiet.computeLuminance(),
        greaterThan(LcbColors.dialogGroup.computeLuminance()));
    expect(LcbColors.dialogFieldText.computeLuminance(), greaterThan(0.7));
    // Secondary labels must be lifted too; leaving them at the original grey
    // would keep them unreadable on the now-dark cards.
    for (final c in [
      LcbColors.accentTint,
      LcbColors.quietLabel,
      LcbColors.fieldHint,
      LcbColors.subtleLabel,
      LcbColors.inputPlaceholder,
      LcbColors.controlBorder,
      LcbColors.altFieldFill,
      LcbColors.categoryChip,
      LcbColors.sheetSurface,
      LcbColors.cancelFill,
    ]) {
      expect(c.computeLuminance(), greaterThan(0.02),
          reason: 'dark token $c should not stay near-black');
    }
    expect(LcbColors.quietLabel.computeLuminance(),
        greaterThan(LcbColors.dialogGroup.computeLuminance()));
    expect(LcbColors.altFieldFill.computeLuminance(), lessThan(0.1));
  });

  // 不能 const：外壳的色值在 build 时读 LcbColors，必须每次重建取当前色板。
  // ignore: prefer_const_constructors
  Widget shellHost() => MaterialApp(
        // ignore: prefer_const_constructors
        home: Scaffold(
          // ignore: prefer_const_constructors
          body: LcbDialogShell(
            shellKey: const ValueKey('dark-shell'),
            title: '标题',
            child: const SizedBox(height: 40),
          ),
        ),
      );

  testWidgets('LcbDialogShell 深色下底色暗、标题亮，浅色下回原值', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    await tester.pumpWidget(shellHost());
    var shell = tester.widget<Container>(find.byKey(const ValueKey('dark-shell')));
    expect((shell.decoration! as BoxDecoration).color, darkPalette.dialogSurface);
    expect(
      tester.widget<Text>(find.text('标题')).style!.color,
      darkPalette.dialogTitle,
    );

    // LcbColors 是静态值，切模式后要重建宿主才会取到新色板（真机靠 App 的
    // setState 重建 MaterialApp），单测这里显式重新 pumpWidget 模拟。
    LcbColors.applyTheme(themeMode: 'light');
    await tester.pumpWidget(shellHost());
    shell = tester.widget<Container>(find.byKey(const ValueKey('dark-shell')));
    expect((shell.decoration! as BoxDecoration).color, lightPalette.dialogSurface);
    expect(
      tester.widget<Text>(find.text('标题')).style!.color,
      lightPalette.dialogTitle,
    );
  });

  testWidgets('单选弹框深色下选项组暗、选项文字亮', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LcbChoiceDialog<String>(
          title: '外观',
          options: const [
            (value: 'a', label: '选项一', hint: null),
            (value: 'b', label: '选项二', hint: '说明'),
          ],
          isCurrent: (v) => v == 'a',
        ),
      ),
    ));
    final group = tester.widget<Container>(
      find.byKey(LcbChoiceDialog.optionsKey),
    );
    expect((group.decoration! as BoxDecoration).color, darkPalette.dialogGroup);
    expect(
      tester.widget<Text>(find.text('选项一')).style!.color,
      darkPalette.dialogTitle,
    );
    expect(
      tester.widget<Text>(find.text('说明')).style!.color,
      darkPalette.sysGray,
    );
  });

  testWidgets('输入弹框深色下输入行暗、文字亮', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    // 输入弹框色值在 build 读 LcbColors，不能 const 化，否则切色板不生效。
    // ignore: prefer_const_constructors
    await tester.pumpWidget(MaterialApp(
      // ignore: prefer_const_constructors
      home: Scaffold(
        // ignore: prefer_const_constructors
        body: LcbInputDialog(
          title: '浏览器标识',
          hint: '请输入',
          current: '',
          presets: const [(label: '预设', value: 'preset')],
        ),
      ),
    ));
    final field = tester.widget<Container>(
      find.byKey(LcbInputDialog.inputKey),
    );
    expect((field.decoration! as BoxDecoration).color, darkPalette.dialogField);
    final input = tester.widget<TextField>(
      find.byKey(const Key('lcb_input_dialog_text_field')),
    );
    expect(input.style!.color, darkPalette.dialogTitle);
    expect(input.decoration!.hintStyle!.color, darkPalette.sidebarLabel);
  });

  testWidgets('确认弹框深色下取消按钮暗底亮字', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showLcbConfirmDialog(
              context: context,
              title: '清理',
              message: '确定清理吗',
              confirmLabel: '清理',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // 取消按钮 = 暗底 + 亮字，不再是浅灰底配深色字。
    expect(
      tester.widget<Text>(find.text('取消')).style!.color,
      darkPalette.dialogTitle,
    );
    final cancelContainer = tester.widget<Container>(
      find.ancestor(
        of: find.text('取消'),
        matching: find.byType(Container),
      ).first,
    );
    expect(
      (cancelContainer.decoration! as BoxDecoration).color,
      darkPalette.dialogField,
    );
  });

  testWidgets('提示弹框深色下正文亮字、按钮紫色底', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showLcbNoticeDialog(
              context: context,
              title: '提示',
              message: '内容看不清吗',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(LcbNoticeDialog.messageKey)).style!.color,
      darkPalette.dialogQuiet,
    );
    final button = tester.widget<ElevatedButton>(
      find.descendant(
        of: find.byKey(LcbNoticeDialog.confirmKey),
        matching: find.byType(ElevatedButton),
      ),
    );
    final style = button.style!.backgroundColor!.resolve({});
    expect(style, darkPalette.primaryDim);
  });

  testWidgets('版本更新说明深色下亮字且外壳暗底', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    const result = UpdateCheckResult.upToDate(
      AppRelease(
        tag: 'v0.4.6',
        notes: '### 新增\n- 深色模式下的更新说明看得清',
        pageUrl: 'https://example.com/release',
        assets: [],
      ),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showUpdateDialog(
              context,
              result,
              skippedVersion: '',
              onSkip: (_) async {},
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 说明正文用 LcbColors.text，深色下为亮色；它所在的卡片外壳必须是暗底。
    expect(
      tester.widget<Text>(find.text('深色模式下的更新说明看得清')).style?.color ??
          LcbColors.text,
      darkPalette.text,
    );
    final shellCard = tester.widget<Container>(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color == darkPalette.dialogSurface,
      ),
    );
    expect(
      (shellCard.decoration! as BoxDecoration).color!.computeLuminance(),
      lessThan(0.1),
    );
  });

  test('releaseNotesView 深色下正文与标题都为亮色', () {
    LcbColors.applyTheme(themeMode: 'dark');
    final view = releaseNotesView('### 标题\n- 正文');
    expect(view, isA<Column>());
    final column = view as Column;
    for (final child in column.children) {
      final text = child is Padding ? child.child : child;
      if (text is Text) {
        expect(text.style?.color ?? LcbColors.text, darkPalette.text);
      } else if (text is Row) {
        final rich = text.children
            .whereType<Expanded>()
            .map((e) => e.child)
            .whereType<Text>();
        for (final t in rich) {
          expect(t.style?.color ?? LcbColors.text, darkPalette.text);
        }
      }
    }
  });

  test('悬浮行 token 浅色白底、深色抬升灰且文字亮', () {
    LcbColors.applyTheme(themeMode: 'light');
    expect(LcbColors.dialogHover, const Color(0xFFFFFFFF));
    expect(LcbColors.hoverFill, const Color(0xFFE8E8EC));
    expect(LcbColors.hoverCircle, const Color(0xFFE4E4E8));
    expect(LcbColors.hoverPill, const Color(0xFFE6E6E6));
    expect(LcbColors.episodePill, const Color(0xFFEFEFEF));
    expect(LcbColors.episodePillSelected, const Color(0xFFEDEBF5));
    LcbColors.applyTheme(themeMode: 'dark');
    for (final hover in [
      LcbColors.dialogHover,
      LcbColors.hoverFill,
      LcbColors.hoverCircle,
      LcbColors.hoverPill,
      LcbColors.episodePill,
      LcbColors.episodePillSelected,
    ]) {
      expect(hover.computeLuminance(), lessThan(0.1));
      expect(LcbColors.text.computeLuminance(), greaterThan(hover.computeLuminance()));
    }
  });

  test('buildBclTheme 的 SnackBar 主题深浅都是深底浅字，深色不翻成浅条', () {
    final light = buildBclTheme(themeMode: 'light');
    final dark = buildBclTheme(themeMode: 'dark');
    for (final theme in [light, dark]) {
      final bg = theme.snackBarTheme.backgroundColor!;
      final fg = theme.snackBarTheme.contentTextStyle!.color!;
      expect(bg.computeLuminance(), lessThan(0.1));
      expect(fg.computeLuminance(), greaterThan(0.7));
    }
    // 浅色保持原 Material 深胶囊近似值，零回归。
    expect(light.snackBarTheme.backgroundColor, lightPalette.snackBarBg);
    expect(dark.snackBarTheme.backgroundColor, darkPalette.snackBarBg);
  });

  testWidgets('交互强调色跟随强调色切换：勾选色不再是写死的 #9186C2', (tester) async {
    const fixedPurple = Color(0xFF9186C2);
    const red = Color(0xFFFF3B30);

    // 默认强调色：勾选色恰为原版紫（零回归）。
    LcbColors.applyAccent(0);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LcbChoiceDialog<String>(
          title: '外观',
          options: const [(value: 'a', label: '当前项', hint: null)],
          isCurrent: (v) => true,
        ),
      ),
    ));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.check)).color,
      fixedPurple,
    );

    // 切到红强调色后，勾选色跟着变红，证明不再写死紫色。
    LcbColors.applyAccent(red.toARGB32());
    // 换 key 强制重建：LcbColors 是静态值，const widget 不会自动取新色板。
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LcbChoiceDialog<String>(
          key: const ValueKey('after-accent'),
          title: '外观',
          options: const [(value: 'a', label: '当前项', hint: null)],
          isCurrent: (v) => true,
        ),
      ),
    ));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.check)).color,
      isNot(fixedPurple),
    );
    expect(tester.widget<Icon>(find.byIcon(Icons.check)).color, LcbColors.primaryDim);
  });

  testWidgets('深色主题下 SnackBar 实际渲染深底浅字', (tester) async {
    // buildBclTheme 已把 palette 切到 dark；这里用它构造主题。
    final theme = buildBclTheme(themeMode: 'dark');
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(body: SizedBox()),
    ));
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).showSnackBar(
      const SnackBar(content: Text('测试提示')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final effective = Theme.of(tester.element(find.byType(SnackBar)));
    expect(
      effective.snackBarTheme.backgroundColor,
      darkPalette.snackBarBg,
    );
    expect(
      effective.snackBarTheme.contentTextStyle!.color,
      darkPalette.snackBarFg,
    );
  });

  // The agreement page kept its original #F6F6F8 card and #1D1D1F title as
  // literals, so it stayed a white card with dark text after the app switched
  // to dark. Its card/title/body/icon tint must now follow the runtime palette
  // while light keeps every sampled value unchanged.
  // ignore: prefer_const_constructors
  Widget agreementHost() => MaterialApp(
        // ignore: prefer_const_constructors
        home: Scaffold(
          // ignore: prefer_const_constructors
          body: SingleChildScrollView(child: UserAgreementContent()),
        ),
      );

  testWidgets('用户协议卡片深色下翻暗文字变亮，浅色回原值', (tester) async {
    void expectAgreementColors(LcbPalette palette) {
      final title = find.text('1. 接受条款');
      final card = find.ancestor(
        of: title,
        matching: find.byType(Container),
      ).first;
      expect(
        (tester.widget<Container>(card).decoration! as BoxDecoration).color,
        palette.dialogGroup,
      );
      expect(tester.widget<Text>(title).style!.color, palette.dialogTitle);
      expect(
        tester.widget<Text>(find.text('最后更新：2026-12-04')).style!.color,
        palette.dialogQuiet,
      );
      expect(
        tester.widget<Text>(find.text(
          '安装或使用来催吧（LaiCuiBa）即视为您已阅读并同意本协议。若您不接受其中任何条款，请停止使用。',
        )).style!.color,
        palette.dialogQuiet,
      );
      expect(LcbColors.accentTint, palette.accentTint);
    }

    LcbColors.applyTheme(themeMode: 'dark');
    await tester.pumpWidget(agreementHost());
    expectAgreementColors(darkPalette);

    LcbColors.applyTheme(themeMode: 'light');
    await tester.pumpWidget(agreementHost());
    expectAgreementColors(lightPalette);
  });
}
