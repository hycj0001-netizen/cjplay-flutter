import 'package:flutter/material.dart';

/// A full set of design tokens for one brightness. Tokens were sampled from
/// BieCuiLe 1.0.6 (Windows, light); the dark set is a standard-material dark
/// interpretation (the original ships ThemeMode but no dark screenshot to
/// sample, so exact dark values are a deliberate "beyond parity" design).
@immutable
class LcbPalette {
  const LcbPalette({
    required this.page,
    required this.surface,
    required this.primary,
    required this.primaryDim,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.text,
    required this.textTitle,
    required this.sidebarLabel,
    required this.textSecondary,
    required this.textTertiary,
    required this.divider,
    required this.searchFill,
    required this.scoreGreen,
    required this.hover,
    required this.card,
    required this.cardDivider,
    required this.topBarBorder,
    required this.chevron,
    required this.switchOff,
    required this.settingsVersion,
    required this.dialogSurface,
    required this.dialogTitle,
    required this.dialogGroup,
    required this.dialogDivider,
    required this.dialogQuiet,
    required this.dialogField,
    required this.dialogFieldText,
    required this.dialogHover,
    required this.hoverFill,
    required this.hoverCircle,
    required this.hoverPill,
    required this.episodePill,
    required this.episodePillSelected,
    required this.episodeAccent,
    required this.accentTint,
    required this.quietLabel,
    required this.fieldHint,
    required this.subtleLabel,
    required this.inputPlaceholder,
    required this.controlBorder,
    required this.altFieldFill,
    required this.categoryChip,
    required this.castAvatarIcon,
    required this.sheetSurface,
    required this.cancelFill,
    required this.snackBarBg,
    required this.snackBarFg,
    required this.sysIndigo,
    required this.sysOrange,
    required this.sysGreen,
    required this.sysBlue,
    required this.sysPink,
    required this.sysPurple,
    required this.sysTeal,
    required this.sysGray,
    required this.sysBlueDark,
    required this.sysViolet,
    required this.sysRed,
    required this.sysSky,
  });

  final Color page;
  final Color surface;
  final Color primary;
  final Color primaryDim;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color text;
  final Color textTitle;
  final Color sidebarLabel;
  final Color textSecondary;
  final Color textTertiary;
  final Color divider;
  final Color searchFill;
  final Color scoreGreen;
  final Color hover;
  final Color card;
  final Color cardDivider;
  final Color topBarBorder;
  final Color chevron;
  final Color switchOff;
  final Color settingsVersion;

  /// Dialog chrome. Light values are byte-identical to the original's sampled
  /// colours so every pixel-aligned light dialog is unchanged; dark values
  /// reuse the dark surface hierarchy so text stays legible on the card.
  final Color dialogSurface;
  final Color dialogTitle;
  final Color dialogGroup;
  final Color dialogDivider;
  final Color dialogQuiet;
  final Color dialogField;
  final Color dialogFieldText;

  /// Row hover inside dialogs: white on light (the original), a lifted grey on
  /// dark so hovered text stays readable instead of light-on-light.
  final Color dialogHover;

  /// Generic row/chip hover fills. Light values are the exact originals; dark
  /// values are lifted grey so hovered text stays readable instead of the
  /// light-on-light wash the hardcoded light values caused in dark mode.
  final Color hoverFill;
  final Color hoverCircle;
  final Color hoverPill;

  /// Episode chip backgrounds (unselected / selected). Light values are the
  /// exact originals; dark values keep them dark so chip text stays readable.
  final Color episodePill;
  final Color episodePillSelected;

  /// 选集胶囊/集数按钮的强调紫。原版深浅两套主题都用 #9186C2（不随主题调亮），
  /// 分页胶囊选中底与集数选中文字共用这一个紫，保证两者高亮对齐。自定义强调色
  /// 时跟随 withAccent 派生。
  final Color episodeAccent;

  /// Tinted square behind accent icons (e.g. the agreement page's calendar).
  /// Light keeps the original literal; dark uses the lifted accent tint so the
  /// icon stays legible instead of a pale block on a dark card.
  final Color accentTint;

  final Color quietLabel;
  final Color fieldHint;
  final Color subtleLabel;
  final Color inputPlaceholder;
  final Color controlBorder;
  final Color altFieldFill;

  final Color categoryChip;

  /// 演员头像占位的人形线条。原版浅色是深灰 #676769（画在浅灰 card 圆底上），
  /// 深色是白色（画在深色 card 圆底上）。只管线条颜色，圆底走 card。
  final Color castAvatarIcon;

  final Color sheetSurface;
  final Color cancelFill;

  /// Snackbar chrome. Both palettes keep a dark capsule with light text (the
  /// original's toast look), so the bottom message stays legible and does not
  /// flip to a light bar when the app goes dark.
  final Color snackBarBg;
  final Color snackBarFg;

  final Color sysIndigo;
  final Color sysOrange;
  final Color sysGreen;
  final Color sysBlue;
  final Color sysPink;
  final Color sysPurple;
  final Color sysTeal;
  final Color sysGray;
  final Color sysBlueDark;
  final Color sysViolet;
  final Color sysRed;
  final Color sysSky;

  /// Returns a copy with the primary family derived from [argb] (0 = keep the
  /// palette's built-in primary). Light: dim blends toward grey, container
  /// toward white. Dark: primary is lifted for contrast, container toward the
  /// dark surface — tuned to keep the same relationships as the light set.
  LcbPalette withAccent(int argb) {
    if (argb == 0) return this;
    final color = Color(argb);
    final dark = surface.computeLuminance() < 0.2;
    final dim = Color.lerp(
      color,
      Color(dark ? 0xFFB0B0B6 : 0xFF8A8A8F),
      0.35,
    ) ?? color;
    return copyWith(
      primary: color,
      primaryDim: dim,
      episodeAccent: dim,
      primaryContainer: Color.lerp(
        color,
        dark ? const Color(0xFF1C1C1E) : Colors.white,
        dark ? 0.78 : 0.9,
      ) ?? color,
      onPrimaryContainer: dim,
    );
  }

  LcbPalette copyWith({
    Color? primary,
    Color? primaryDim,
    Color? episodeAccent,
    Color? primaryContainer,
    Color? onPrimaryContainer,
  }) =>
      LcbPalette(
        page: page,
        surface: surface,
        primary: primary ?? this.primary,
        primaryDim: primaryDim ?? this.primaryDim,
        episodeAccent: episodeAccent ?? this.episodeAccent,
        primaryContainer: primaryContainer ?? this.primaryContainer,
        onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
        text: text,
        textTitle: textTitle,
        sidebarLabel: sidebarLabel,
        textSecondary: textSecondary,
        textTertiary: textTertiary,
        divider: divider,
        searchFill: searchFill,
        scoreGreen: scoreGreen,
        hover: hover,
        card: card,
        cardDivider: cardDivider,
        topBarBorder: topBarBorder,
        chevron: chevron,
      switchOff: switchOff,
      settingsVersion: settingsVersion,
      dialogSurface: dialogSurface,
      dialogTitle: dialogTitle,
      dialogGroup: dialogGroup,
      dialogDivider: dialogDivider,
      dialogQuiet: dialogQuiet,
      dialogField: dialogField,
      dialogFieldText: dialogFieldText,
      dialogHover: dialogHover,
      hoverFill: hoverFill,
      hoverCircle: hoverCircle,
      hoverPill: hoverPill,
      episodePill: episodePill,
      episodePillSelected: episodePillSelected,
      accentTint: accentTint,
      quietLabel: quietLabel,
      fieldHint: fieldHint,
      subtleLabel: subtleLabel,
      inputPlaceholder: inputPlaceholder,
      controlBorder: controlBorder,
      altFieldFill: altFieldFill,
      categoryChip: categoryChip,
      castAvatarIcon: castAvatarIcon,
      sheetSurface: sheetSurface,
      cancelFill: cancelFill,
      snackBarBg: snackBarBg,
      snackBarFg: snackBarFg,
      sysIndigo: sysIndigo,
        sysOrange: sysOrange,
        sysGreen: sysGreen,
        sysBlue: sysBlue,
        sysPink: sysPink,
        sysPurple: sysPurple,
        sysTeal: sysTeal,
        sysGray: sysGray,
        sysBlueDark: sysBlueDark,
        sysViolet: sysViolet,
        sysRed: sysRed,
        sysSky: sysSky,
      );
}

/// Exact light tokens sampled from the original — the default, so every
/// existing pixel-aligned screen is unchanged until the user picks another mode.
const lightPalette = LcbPalette(
  page: Color(0xFFF5F5F7),
  surface: Color(0xFFFFFFFF),
  primary: Color(0xFF7B68EE),
  primaryDim: Color(0xFF9186C2),
  primaryContainer: Color(0xFFE7E5F0),
  onPrimaryContainer: Color(0xFF9186C2),
  text: Color(0xFF1C1C1E),
  textTitle: Color(0xFF6E6E73),
  sidebarLabel: Color(0xFF98989D),
  textSecondary: Color(0xFF8A8A8F),
  textTertiary: Color(0xFFB0B0B6),
  divider: Color(0xFFE9E9EC),
  searchFill: Color(0xFFEFEFF2),
  scoreGreen: Color(0xFF00B51D),
  hover: Color(0xFFEDECF2),
  card: Color(0xFFF6F6F8),
  cardDivider: Color(0xFFF0F0F3),
  topBarBorder: Color(0xFFE5E5EA),
  chevron: Color(0xFFC7C7CC),
  switchOff: Color(0xFFE2E2E2),
  settingsVersion: Color(0xFFB3B3B6),
  // Dialog chrome must stay byte-identical to the original in light mode:
  // these are the exact literals that used to be scattered across dialogs.
  dialogSurface: Color(0xFFFFFFFF),
  dialogTitle: Color(0xFF1D1D1F),
  dialogGroup: Color(0xFFF6F6F8),
  dialogDivider: Color(0xFFEDEDF0),
  dialogQuiet: Color(0xFF6E6E73),
  dialogField: Color(0xFFEFEFF2),
  dialogFieldText: Color(0xFF3A3A3C),
  dialogHover: Color(0xFFFFFFFF),
  hoverFill: Color(0xFFE8E8EC),
  hoverCircle: Color(0xFFE4E4E8),
  hoverPill: Color(0xFFE6E6E6),
  episodePill: Color(0xFFEFEFEF),
  episodePillSelected: Color(0xFFEDEBF5),
  episodeAccent: Color(0xFF9186C2),
  accentTint: Color(0xFFEFEAF8),
  quietLabel: Color(0xFF8E8E93),
  fieldHint: Color(0xFF98989D),
  subtleLabel: Color(0xFF8A8A8F),
  inputPlaceholder: Color(0xFFA9A9AE),
  controlBorder: Color(0xFFC7C7CC),
  altFieldFill: Color(0xFFF2F2F7),
  categoryChip: Color(0xFFF2F2F2),
  castAvatarIcon: Color(0xFF676769),
  sheetSurface: Color(0xFFE8E8E9),
  cancelFill: Color(0xFFECECED),
  // Matches the Material 3 inverseSurface/onInverseSurface the light theme
  // already renders today (measured #312F36 / #F4EFF7) — zero regression.
  snackBarBg: Color(0xFF312F36),
  snackBarFg: Color(0xFFF4EFF7),
  sysIndigo: Color(0xFF5856D6),
  sysOrange: Color(0xFFFF9500),
  sysGreen: Color(0xFF34C759),
  sysBlue: Color(0xFF007AFF),
  sysPink: Color(0xFFFF2D55),
  sysPurple: Color(0xFFAF52DE),
  sysTeal: Color(0xFF32ADE6),
  sysGray: Color(0xFF8E8E93),
  sysBlueDark: Color(0xFF3478F6),
  sysViolet: Color(0xFF8E5CF7),
  sysRed: Color(0xFFFF3B30),
  sysSky: Color(0xFF12B7F5),
);

/// Standard-material dark interpretation. Surface hierarchy is inverted
/// (page darkest, cards progressively lighter), system icon colours are lifted
/// for contrast on dark backgrounds, and text roles collapse toward white.
const darkPalette = LcbPalette(
  page: Color(0xFF000000),
  surface: Color(0xFF1C1C1E),
  primary: Color(0xFF9B8AFF),
  primaryDim: Color(0xFFB0A6D9),
  primaryContainer: Color(0xFF393253),
  onPrimaryContainer: Color(0xFFD7D1EE),
  text: Color(0xFFF5F5F7),
  textTitle: Color(0xFF98989D),
  sidebarLabel: Color(0xFF8E8E93),
  textSecondary: Color(0xFFA1A1A6),
  textTertiary: Color(0xFF6E6E73),
  divider: Color(0xFF38383A),
  searchFill: Color(0xFF2C2C2E),
  scoreGreen: Color(0xFF30D158),
  hover: Color(0xFF3A3A3C),
  card: Color(0xFF2C2C2E),
  cardDivider: Color(0xFF3A3A3C),
  topBarBorder: Color(0xFF3A3A3C),
  chevron: Color(0xFF6E6E73),
  switchOff: Color(0xFF39393D),
  settingsVersion: Color(0xFF6E6E73),
  // Dark dialogs invert the hierarchy: card body above the page, text and
  // quiet labels lifted so they read on the dark card.
  dialogSurface: Color(0xFF1C1C1E),
  dialogTitle: Color(0xFFF5F5F7),
  dialogGroup: Color(0xFF2C2C2E),
  dialogDivider: Color(0xFF3A3A3C),
  dialogQuiet: Color(0xFFA1A1A6),
  dialogField: Color(0xFF2C2C2E),
  dialogFieldText: Color(0xFFF5F5F7),
  dialogHover: Color(0xFF3A3A3C),
  hoverFill: Color(0xFF3A3A3C),
  hoverCircle: Color(0xFF3A3A3C),
  hoverPill: Color(0xFF3A3A3C),
  episodePill: Color(0xFF2C2C2E),
  episodePillSelected: Color(0xFF2E2C38),
  episodeAccent: Color(0xFF9186C2),
  accentTint: Color(0xFF393253),
  quietLabel: Color(0xFFA1A1A6),
  fieldHint: Color(0xFFA1A1A6),
  subtleLabel: Color(0xFFA1A1A6),
  inputPlaceholder: Color(0xFFA1A1A6),
  controlBorder: Color(0xFF3A3A3C),
  altFieldFill: Color(0xFF2C2C2E),
  categoryChip: Color(0xFF2C2C2E),
  castAvatarIcon: Color(0xFFFFFFFF),
  sheetSurface: Color(0xFF2C2C2E),
  cancelFill: Color(0xFF3A3A3C),
  // Keep the same dark capsule in dark mode instead of letting Material flip
  // inverseSurface to a light bar that clashes with the dark UI.
  snackBarBg: Color(0xFF3A3A3C),
  snackBarFg: Color(0xFFF5F5F7),
  sysIndigo: Color(0xFF7D7BFF),
  sysOrange: Color(0xFFFF9F0A),
  sysGreen: Color(0xFF30D158),
  sysBlue: Color(0xFF0A84FF),
  sysPink: Color(0xFFFF375F),
  sysPurple: Color(0xFFBF5AF2),
  sysTeal: Color(0xFF64D2FF),
  sysGray: Color(0xFF98989D),
  sysBlueDark: Color(0xFF409CFF),
  sysViolet: Color(0xFFA77BFF),
  sysRed: Color(0xFFFF453A),
  sysSky: Color(0xFF64D2FF),
);

/// Design tokens, resolved at runtime from the active [LcbPalette]. All reads
/// are getters so a theme-mode or accent change recolors every widget on the
/// next rebuild; the built-in light values are byte-identical to the original.
abstract final class LcbColors {
  static LcbPalette _active = lightPalette;

  static LcbPalette get activePalette => _active;
  static bool get isDark => _active.surface.computeLuminance() < 0.2;

  /// Built-in violet constants (light baseline) kept for callers that need a
  /// stable value (tests, the accent dialog's default swatch).
  static const primaryBuiltin = Color(0xFF7B68EE);
  static const primaryDimBuiltin = Color(0xFF9186C2);
  static const primaryContainerBuiltin = Color(0xFFE7E5F0);
  static const onPrimaryContainerBuiltin = primaryDimBuiltin;

  /// Resolves the whole palette from theme mode + platform brightness + accent.
  /// [themeMode] is one of 'light' / 'dark' / 'system'; 'system' follows
  /// [platformBrightness]. [accent] is AppSettings.customAccent ARGB (0 = built-in).
  static void applyTheme({
    String themeMode = 'system',
    Brightness platformBrightness = Brightness.light,
    int accent = 0,
  }) {
    final dark = themeMode == 'dark' ||
        (themeMode != 'light' && platformBrightness == Brightness.dark);
    _active = (dark ? darkPalette : lightPalette).withAccent(accent);
  }

  /// Accent-only convenience used by existing callers/tests; keeps the current
  /// brightness so applying an accent never flips the mode back to light.
  static void applyAccent(int argb) {
    final dark = isDark;
    _active = (dark ? darkPalette : lightPalette).withAccent(argb);
  }

  static Color get page => _active.page;
  static Color get surface => _active.surface;
  static Color get primary => _active.primary;
  static Color get primaryDim => _active.primaryDim;
  static Color get primaryContainer => _active.primaryContainer;
  static Color get onPrimaryContainer => _active.onPrimaryContainer;
  static Color get text => _active.text;
  static Color get textTitle => _active.textTitle;
  static Color get sidebarLabel => _active.sidebarLabel;
  static Color get textSecondary => _active.textSecondary;
  static Color get textTertiary => _active.textTertiary;
  static Color get divider => _active.divider;
  static Color get searchFill => _active.searchFill;
  static Color get scoreGreen => _active.scoreGreen;
  static Color get hover => _active.hover;
  static Color get card => _active.card;
  static Color get cardDivider => _active.cardDivider;
  static Color get topBarBorder => _active.topBarBorder;
  static Color get chevron => _active.chevron;
  static Color get switchOff => _active.switchOff;
  static Color get settingsQuiet => textTitle;
  static Color get settingsVersion => _active.settingsVersion;
  static Color get dialogSurface => _active.dialogSurface;
  static Color get dialogTitle => _active.dialogTitle;
  static Color get dialogGroup => _active.dialogGroup;
  static Color get dialogDivider => _active.dialogDivider;
  static Color get dialogQuiet => _active.dialogQuiet;
  static Color get dialogField => _active.dialogField;
  static Color get dialogFieldText => _active.dialogFieldText;
  static Color get dialogHover => _active.dialogHover;
  static Color get hoverFill => _active.hoverFill;
  static Color get hoverCircle => _active.hoverCircle;
  static Color get hoverPill => _active.hoverPill;
  static Color get episodePill => _active.episodePill;
  static Color get episodePillSelected => _active.episodePillSelected;
  static Color get episodeAccent => _active.episodeAccent;
  static Color get accentTint => _active.accentTint;
  static Color get quietLabel => _active.quietLabel;
  static Color get fieldHint => _active.fieldHint;
  static Color get subtleLabel => _active.subtleLabel;
  static Color get inputPlaceholder => _active.inputPlaceholder;
  static Color get controlBorder => _active.controlBorder;
  static Color get altFieldFill => _active.altFieldFill;
  static Color get categoryChip => _active.categoryChip;
  static Color get castAvatarIcon => _active.castAvatarIcon;
  static Color get sheetSurface => _active.sheetSurface;
  static Color get cancelFill => _active.cancelFill;
  static Color get snackBarBg => _active.snackBarBg;
  static Color get snackBarFg => _active.snackBarFg;
  static Color get sysIndigo => _active.sysIndigo;
  static Color get sysOrange => _active.sysOrange;
  static Color get sysGreen => _active.sysGreen;
  static Color get sysBlue => _active.sysBlue;
  static Color get sysPink => _active.sysPink;
  static Color get sysPurple => _active.sysPurple;
  static Color get sysTeal => _active.sysTeal;
  static Color get sysGray => _active.sysGray;
  static Color get sysBlueDark => _active.sysBlueDark;
  static Color get sysViolet => _active.sysViolet;
  static Color get sysRed => _active.sysRed;
  static Color get sysSky => _active.sysSky;
}

/// 圆角令牌。所有取值都能在现状里找到出处，不是新设计的尺度：
/// 6 / 12 / 13 / 14 是原版 1.1.9 实测值（分类 chip、海报卡、表单输入框、
/// 设置卡），其中 13 被样式基线测试锁定，不能改。
///
/// 收敛只动**没有基线锁定**的值：9 / 5 / 7 / 11 / 17 / 18 共 21 处，
/// 按最近档归位，逐处差异 ≤2px。13 与 15 保留 —— 前者是表单输入框的实测值，
/// 后者是开关胶囊（高度 30）的半径，都不是漂移。
abstract final class LcbRadius {
  /// 贴合线：进度条、细分隔。
  static const hairline = 2.0;

  /// 小标签、角标底板。
  static const xs = 4.0;

  /// 分类 chip（原版实测 6）。
  static const chip = 6.0;

  /// 小控件：行内按钮、图标底。
  static const sm = 8.0;

  /// 搜索框、行控件、次级按钮。
  static const control = 10.0;

  /// 媒体卡、对话框内的块（原版海报卡 12）。
  static const card = 12.0;

  /// 表单输入框（原版实测 13，与卡片的 12 是两档，不是笔误）。
  static const field = 13.0;

  /// 设置卡、信息面板（原版实测 14）。
  static const panel = 14.0;

  /// 大面板、弹层、底部 sheet。
  static const sheet = 16.0;

  /// 唯一的有理由例外：420 宽的追更 sheet 在原版里明显更圆，
  /// 归到 16 会肉眼可见地变方，因此单列一档。
  static const sheetLarge = 28.0;

  /// 胶囊的半径必须等于高度的一半，写成字面量后按钮一改高就不圆了。
  /// 现存的 25 / 24 / 21 / 15 / 3 都是这么来的（50 / 48 / 42 / 30 / 6 高），
  /// 改用本函数或 [pillBorder]。
  static BorderRadius pill(double height) => BorderRadius.circular(height / 2);

  /// 胶囊描边，用于 `shape:` 参数。
  static const pillBorder = StadiumBorder();
}

/// 字号令牌。取值来自现状出现频次，并与 [buildBclTheme] 已声明的
/// textTheme 档位对齐 —— 12 / 13 / 11.5 / 11 在原版里本来就分层存在。
///
/// 新增这一层的原因是 [body]：`fontSize: 12.5` 出现 81 次，是事实上的
/// 正文尺寸，但它没有名字，于是每一处都得重新写一遍字面量，也就每次都
/// 有机会写成 12 或 13。
abstract final class LcbType {
  /// 角标、计数、极小注释。
  static const micro = 10.0;

  /// 次级标签（textTheme.labelSmall）。
  static const labelSmall = 11.0;

  /// 标签（textTheme.labelMedium）。
  static const label = 11.5;

  /// 注释文字（textTheme.bodySmall）。
  static const caption = 12.0;

  /// 正文（出现 81 次的事实标准）。
  static const body = 12.5;

  /// 正文强调、按钮文字（textTheme.bodyMedium / titleSmall）。
  static const bodyLarge = 13.0;

  /// 列表主文字、卡片标题（textTheme.bodyLarge）。
  static const title = 14.0;

  /// 区块标题（textTheme.titleMedium）。
  static const subtitle = 15.0;

  /// 页面区块大标题。
  static const section = 16.0;

  /// 详情页标题（textTheme.titleLarge）。
  static const heading = 18.0;

  /// 大标题。
  static const display = 20.0;

  /// 主视觉标题。
  static const hero = 28.0;
}

/// 间距令牌。只供新代码使用，存量不做机械替换 —— 理由见下方注释。
///
/// 间距的语义完全依赖布局上下文：同一个 8，可能是卡片间距、可能是内边距、
/// 也可能是图标与文字的空隙。把 721 处字面量替换成 `LcbSpace.gap` 会
/// 降低可读性而不增加约束力，因为「gap」本身没有信息量。
/// 间距真正的规则是 4px 网格（含 2px 半档），这条规则由
/// `tool/verify_style.dart` 的 lint 守住，比 token 更有效。
abstract final class LcbSpace {
  static const grid = 4.0;
  static const half = 2.0;

  /// 网格上取整数倍，等价于 `4 * n`，供新代码表达意图。
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
}

abstract final class LcbMetrics {
  static const sidebarWidth = 224.0;
  static const headerHeight = 60.0;

  /// Content gutter, measured: the first card starts at 272 screen / 264 content.
  static const pagePadding = 40.0;
  static const settingsPaddingLeft = 40.0;
  static const settingsPaddingRight = 40.0;

  /// 设置子页的左右留白：1.1.9 实测卡片距侧栏 16、距右缘 16（右缘另有 8px
  /// 滚动条）；根列表仍是 40。原版根页和子页就是两种宽度，子页几乎铺满。
  static const settingsSubGutter = 16.0;

  /// 设置子页内容顶部留白：1.1.9 实测首张卡片顶距 60px 页头分隔线 9px。
  static const settingsSubTopGap = 8.0;

  /// A 411dp phone had only 331dp of content with the desktop 40px gutter,
  /// which turned poster rails into ~45px slivers and crushed the detail hero.
  /// The bottom-nav breakpoint is the single source of truth for "phone".
  static const pagePaddingPhone = 16.0;
  static const settingsPaddingPhone = 16.0;

  static double pagePaddingFor(double width) =>
      width < 600 ? pagePaddingPhone : pagePadding;

  static double settingsPaddingFor(double width) =>
      width < 600 ? settingsPaddingPhone : settingsPaddingLeft;

  static double settingsPaddingRightFor(double width) =>
      width < 600 ? settingsPaddingPhone : settingsPaddingRight;
  static const contentMaxWidth = 1600.0;

  /// Vertical poster card, measured 196x294 (exactly 2:3) with an 18px gutter.
  static const posterWidth = 196.0;
  static const posterGap = 18.0;
  /// 海报卡、设置卡、chip 的圆角统一由 [LcbRadius] 提供；这里不再保留
  /// 转发常量 —— 两个名字指向同一个值，只是给后来者多一次选错的机会。

  /// Row box excluding the 1px divider under it. Six rows plus five dividers
  /// span 417px in the original (90..507), i.e. 69.5 per row in total.
  static const settingsRowHeight = 68.5;

  /// Rows without a subtitle collapse to this: the 关于 card measures 62px on
  /// its single-line rows against 68.5 for the two-line rows beside them.
  static const settingsRowCompactHeight = 62.0;

  /// Hero height is adaptive: min(contentWidth * 0.37, windowHeight * 0.54).
  /// Fitted against 1920x1040 (561) and 1400x900 (430).
  static const heroWidthFactor = 0.37;
  static const heroHeightFactor = 0.549;
}

abstract final class LcbText {
  static const display = 'LcbSerif';
  static const body = 'Microsoft YaHei UI';
}

/// Resolves [themeMode] ('light'/'dark'/'system') against [platformBrightness]
/// to the concrete brightness the app should render with.
Brightness resolvedBrightness(
  String themeMode,
  Brightness platformBrightness,
) =>
    themeMode == 'dark' ||
            (themeMode != 'light' && platformBrightness == Brightness.dark)
        ? Brightness.dark
        : Brightness.light;

/// [accent] is AppSettings.customAccent ARGB; 0 = built-in. [themeMode] is
/// AppSettings.themeMode ('light'/'dark'/'system'); 'system' follows
/// [platformBrightness]. The palette is applied before building so ThemeData
/// and widgets that read LcbColors directly use the same resolved values.
ThemeData buildBclTheme({
  double fontScale = 1.0,
  String? fontFamily,
  int accent = 0,
  String themeMode = 'system',
  Brightness platformBrightness = Brightness.light,
}) {
  LcbColors.applyTheme(
    themeMode: themeMode,
    platformBrightness: platformBrightness,
    accent: accent,
  );
  final brightness = resolvedBrightness(themeMode, platformBrightness);
  final bodyFont = fontFamily?.trim().isNotEmpty == true
      ? fontFamily!.trim()
      : LcbText.body;
  final scheme = ColorScheme.fromSeed(
    seedColor: LcbColors.primary,
    brightness: brightness,
  ).copyWith(
    primary: LcbColors.primary,
    onPrimary: brightness == Brightness.dark ? Colors.black : Colors.white,
    primaryContainer: LcbColors.primaryContainer,
    onPrimaryContainer: LcbColors.onPrimaryContainer,
    surface: LcbColors.surface,
    onSurface: LcbColors.text,
    outlineVariant: LcbColors.divider,
  );

  TextStyle body(double size, FontWeight weight, Color color,
          {double? height, double? spacing}) =>
      TextStyle(
        fontFamily: bodyFont,
        fontSize: size * fontScale,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: spacing,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: LcbColors.page,
    canvasColor: LcbColors.surface,
    dividerColor: LcbColors.divider,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: LcbColors.hover,
    fontFamily: bodyFont,
    textTheme: TextTheme(
      displayLarge: body(40, FontWeight.w600, LcbColors.text, height: 1.15),
      displayMedium: body(34, FontWeight.w600, LcbColors.text, height: 1.15),
      displaySmall: body(28, FontWeight.w600, LcbColors.text, height: 1.2),
      titleLarge: body(18, FontWeight.w600, LcbColors.text, height: 1.3),
      titleMedium: body(15, FontWeight.w600, LcbColors.text, height: 1.3),
      titleSmall: body(13, FontWeight.w500, LcbColors.text, height: 1.3),
      bodyLarge: body(14, FontWeight.w400, LcbColors.text, height: 1.45),
      bodyMedium: body(13, FontWeight.w400, LcbColors.text, height: 1.45),
      bodySmall: body(12, FontWeight.w400, LcbColors.textSecondary, height: 1.4),
      labelLarge: body(13, FontWeight.w600, LcbColors.text),
      labelMedium: body(11.5, FontWeight.w500, LcbColors.textSecondary, spacing: 0.2),
      labelSmall: body(11, FontWeight.w500, LcbColors.textSecondary, spacing: 0.4),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: LcbColors.snackBarBg,
      contentTextStyle: TextStyle(
        fontFamily: bodyFont,
        fontSize: LcbType.title,
        color: LcbColors.snackBarFg,
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      // Deliberately wider than the platform default for easier dragging;
      // radius, color and margin still follow Flutter's desktop defaults
      // (the original's native bar). The thumb fades in while scrolling,
      // matching the original's on-demand scrollbar.
      thickness: WidgetStateProperty.all(12),
    ),
  );
}

/// Serif family used by the original for section and hero headlines.
TextStyle serifStyle(
  double size, {
  FontWeight weight = FontWeight.w600,
  Color? color,
  double? height,
}) =>
    TextStyle(
      fontFamily: LcbText.display,
      fontSize: size,
      fontWeight: weight,
      color: color ?? LcbColors.text,
      height: height,
    );
