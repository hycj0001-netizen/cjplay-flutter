import 'package:flutter/cupertino.dart';

import '../models/models.dart';

/// Sidebar model: four groups with a label each, matching the original 1.1.9.
///
/// Production navigation state, not fixture data. Both the desktop sidebar and
/// the compact bottom bar read from this single list, so the two views cannot
/// drift apart. The original draws its glyphs from CupertinoIcons, not Material
/// Icons, so the shapes are kept as-is.
const List<(String, List<(IconData, String, LcbPage)>)> navGroups = [
  ('媒体库', [(CupertinoIcons.home, '首页', LcbPage.home)]),
  ('来源', [(CupertinoIcons.tray_2, '资源', LcbPage.resources)]),
  ('列表', [(CupertinoIcons.heart, '我的', LcbPage.mine)]),
  ('其他', [(CupertinoIcons.gear, '设置', LcbPage.settings)]),
];

/// 1.1.9「导航栏」四个入口的 id。存进 AppSettings.navOrder 的就是这组值。
/// id 与设置页四行、抽屉项一一对应，排序只改显示顺序，不改页面语义。
const int lcbNavEntryMedia = 0;
const int lcbNavEntryMine = 1;
const int lcbNavEntrySource = 2;
const int lcbNavEntrySettings = 3;

/// 入口 id → 抽屉项（图标、文案、页面）。侧栏分组 caption 属于桌面抽屉，
/// 底栏不显示 caption，两边共用这份 id 到页面的映射，排序/显隐只作用在它上面。
const Map<int, (IconData, String, LcbPage)> lcbNavEntryById = {
  lcbNavEntryMedia: (CupertinoIcons.home, '首页', LcbPage.home),
  lcbNavEntryMine: (CupertinoIcons.heart, '我的', LcbPage.mine),
  lcbNavEntrySource: (CupertinoIcons.tray_2, '资源', LcbPage.resources),
  lcbNavEntrySettings: (CupertinoIcons.gear, '设置', LcbPage.settings),
};

/// 入口 id → 显隐键（存在 AppSettings.extra）。设置入口没有这一项：它按 1.1.9
/// 说明「设置入口不能隐藏」永远显示，开关在子页里是禁用态。
const Map<int, String> lcbNavEntryHideKey = {
  lcbNavEntryMedia: 'navEntryMedia',
  lcbNavEntryMine: 'navEntryMine',
  lcbNavEntrySource: 'navEntrySource',
};

/// 按当前设置解析出可见的抽屉项顺序。隐藏项被过滤，设置入口始终保留。
/// [enabled] 传 AppSettings.extra；顺序传 AppSettings.navOrder。
List<(IconData, String, LcbPage)> resolvedNavItems(
  List<int> order,
  Map<String, Object?> enabled,
) {
  final items = <(IconData, String, LcbPage)>[];
  for (final id in order) {
    final entry = lcbNavEntryById[id];
    if (entry == null) continue;
    final key = lcbNavEntryHideKey[id];
    if (key != null && enabled[key] == false) continue;
    items.add(entry);
  }
  // 脏数据（order 缺了设置）也要保证设置入口存在，否则用户无法回到设置页。
  if (!items.any((e) => e.$3 == LcbPage.settings)) {
    items.add(lcbNavEntryById[lcbNavEntrySettings]!);
  }
  return items;
}

/// 桌面抽屉的分组 caption。排序只重排同一份抽屉项，caption 跟随入口，
/// 所以顺序变了 caption 也跟着走，不会出现「媒体库」标题配「资源」项。
const Map<int, String> lcbNavEntryGroup = {
  lcbNavEntryMedia: '媒体库',
  lcbNavEntrySource: '来源',
  lcbNavEntryMine: '列表',
  lcbNavEntrySettings: '其他',
};

/// 桌面抽屉按当前顺序/显隐解析出的分组列表。每项一个分组，caption 跟随入口。
/// 与 [resolvedNavItems] 同源，保证侧栏与底栏的顺序、显隐永不漂移。
List<(String, List<(IconData, String, LcbPage)>)> resolvedNavGroups(
  List<int> order,
  Map<String, Object?> enabled,
) {
  final groups = <(String, List<(IconData, String, LcbPage)>)>[];
  for (final id in order) {
    final entry = lcbNavEntryById[id];
    if (entry == null) continue;
    final key = lcbNavEntryHideKey[id];
    if (key != null && enabled[key] == false) continue;
    groups.add((lcbNavEntryGroup[id] ?? '', [entry]));
  }
  if (!groups.any((g) => g.$2.any((e) => e.$3 == LcbPage.settings))) {
    groups.add((
      lcbNavEntryGroup[lcbNavEntrySettings]!,
      [lcbNavEntryById[lcbNavEntrySettings]!],
    ));
  }
  return groups;
}

/// 1.1.9 merged 收藏 / 历史 into one 我的 rail entry with three tabs.
const int lcbMineTabHistory = 0;
const int lcbMineTabFavorites = 1;
const int lcbMineTabFollow = 2;

/// 「我的界面」三个 tab 的展示文案。页头与设置页共用，排序改了以后两处
/// 不会各记一份标签。未知 id 回退历史，配合 AppSettings 的排列校验兜底。
String lcbMineTabLabel(int tab) => switch (tab) {
      lcbMineTabFavorites => '收藏',
      lcbMineTabFollow => '追剧',
      _ => '历史',
    };

/// Bumped by 「我的 → 追剧」页头的刷新按钮; FollowCalendarPage listens and
/// re-fetches from the real account instead of showing a fake refreshed state.
final ValueNotifier<int> lcbFollowCalendarRefresh = ValueNotifier<int>(0);

/// Settings sub-page referenced by the home-page Node install deep link, shared
/// by the guide and SettingsPage so the link and the row cannot drift apart.
/// The Android Node.js runtime install row lives in 第三方环境插件配置.
const String lcbThirdPartyEnvSub = '第三方环境插件配置';

/// Lets any page ask the shell to start playing a card.
///
/// The player is owned by the shell (it needs the store, the session keys and
/// the resume point in one place), so a hero's 播放 button cannot open it
/// itself. Without this the button existed and did nothing.
///
/// [episodeIndex] is only for callers that already know the episode they mean
/// (a history row); everything else leaves it null and the shell resumes the
/// episode the title was last watched on.
class LcbPlayScope extends InheritedWidget {
  const LcbPlayScope({super.key, required this.play, required super.child});

  /// Starts playback for [item], resolving its full record first.
  final void Function(MediaItem item, {int? episodeIndex}) play;

  static LcbPlayScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LcbPlayScope>();

  /// No-op when no shell is above (widget tests that render a page alone).
  static void playOf(
    BuildContext context,
    MediaItem item, {
    int? episodeIndex,
  }) => maybeOf(context)?.play(item, episodeIndex: episodeIndex);

  @override
  bool updateShouldNotify(LcbPlayScope oldWidget) => play != oldWidget.play;
}

/// Lets a page switch the sidebar's page (home → 历史, and back).
class LcbNavScope extends InheritedWidget {
  const LcbNavScope({super.key, required this.openPage, required super.child});

  /// [settingsSub] lets a caller land directly on a settings sub-page instead
  /// of dropping the user on the root list and making them hunt for the row.
  final void Function(LcbPage page, {String? settingsSub}) openPage;

  static LcbNavScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LcbNavScope>();

  static void openOf(
    BuildContext context,
    LcbPage page, {
    String? settingsSub,
  }) => maybeOf(context)?.openPage(page, settingsSub: settingsSub);

  @override
  bool updateShouldNotify(LcbNavScope oldWidget) =>
      openPage != oldWidget.openPage;
}

/// Lets a rail's 「查看全部」open the category grid, and the browse panel hand
/// its picks to the same grid.
///
/// Opening is refused when there is no category id: a mount's 影片库 is not a
/// site category, and inventing an id for it would ask the source for
/// something that does not exist.
class LcbGridScope extends InheritedWidget {
  const LcbGridScope({
    super.key,
    required this.open,
    this.openLocal,
    required super.child,
  });

  final void Function(
    String title,
    String typeId,
    Map<String, String> filters,
  )
  open;

  /// A rail that is not a site category (an IPTV group) still owns a real set
  /// of channels. They are already in memory, so this opens the same grid with
  /// those items instead of inventing a category id and asking the source for
  /// pages it cannot answer.
  final void Function(String title, List<MediaItem> items)? openLocal;

  static LcbGridScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LcbGridScope>();

  static void openOf(
    BuildContext context,
    String? title,
    String? typeId, {
    Map<String, String> filters = const {},
  }) {
    if (title == null || typeId == null || typeId.isEmpty) return;
    maybeOf(context)?.open(title, typeId, filters);
  }

  /// Opens the full list of a local rail. No-op when no shell is above (widget
  /// tests that render a page alone).
  static void openLocalOf(
    BuildContext context,
    String? title,
    List<MediaItem> items,
  ) {
    if (title == null || items.isEmpty) return;
    maybeOf(context)?.openLocal?.call(title, items);
  }

  @override
  bool updateShouldNotify(LcbGridScope oldWidget) =>
      open != oldWidget.open || openLocal != oldWidget.openLocal;
}
