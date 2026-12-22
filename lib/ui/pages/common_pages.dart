import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/detail_nav.dart';
import '../../core/nav.dart' show lcbMineTabFollow, lcbMineTabHistory;
import '../../core/resources_state.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/store.dart';
import 'follow_calendar_page.dart';
import '../widgets/add_source_menu.dart' show showAddSourceMenu;
import '../widgets/choice_dialog.dart'
    show LcbChoiceOption, showLcbChoiceDialog;
import '../widgets/l10n_text.dart';
import '../widgets/media_card.dart';
import '../widgets/poster_art.dart';
import '../widgets/remote_focusable.dart';
import '../widgets/search_field.dart';
import '../widgets/source_dialogs.dart';

/// 资源页：源订阅与网络挂载的列表。
///
/// The original shows each source as a white card with a light-grey icon that
/// varies with the source type (TVBox / CatVod / Emby / Mount), a bold name, a
/// blue "当前使用 · N 部" status line, a red latency value on the right and a
/// "···" overflow button. The list is read from the store's persisted source
/// list and tapping a card switches the active source.
///
/// The header's three tool icons drive the view from here through [state]:
/// 三条滑块横线 toggles grouping, 放大镜 opens the filter row, 对勾圆圈 turns the
/// cards into checkboxes. None of them touch the stored sources — leaving the
/// mode puts the list straight back.
class ResourcesPage extends StatelessWidget {
  const ResourcesPage({super.key, required this.state});

  final LcbResources state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final store = StoreScope.of(context);
        final all = store.sources;
        if (all.isEmpty) {
          return Center(
            child: _EmptyHint(
              // Same glyph as the 资源 bottom-nav entry (lcbNavEntrySource).
              icon: CupertinoIcons.tray_2,
              title: '还没有资源',
              subtitle: '添加 Emby 服务器或 TVBox 影视源后，就能在“首页”里看到海报墙。',
              actionLabel: '添加资源',
              onAction: () => showAddSourceMenu(context),
            ),
          );
        }

        final current = store.currentSourceId;
        final query = state.query.trim().toLowerCase();
        final visible = <SourceInfo>[
          for (final source in all)
            if (query.isEmpty || _matches(source, query)) source,
        ];

        final width = MediaQuery.sizeOf(context).width;
        final padding = EdgeInsets.fromLTRB(
          LcbMetrics.settingsPaddingFor(width),
          6,
          LcbMetrics.settingsPaddingRightFor(width),
          40,
        );
        final searchBar = state.filtering
            ? _ResourceSearchBar(state: state, total: all.length)
            : null;
        final footer = state.selecting
            ? _SelectFooter(
                state: state,
                visibleIds: [for (final source in visible) source.id],
              )
            : null;

        // 平铺视图才让拖动改顺序：分组视图里卡片的邻居是别的组，拖过去没有
        // 唯一含义；多选时整张卡片要点来勾选，拖动手势会和它抢。
        //
        // 1.1.9 的多选底栏钉在窗口最底部，不随列表内容多少上下移动。所以列表
        // 只负责滚动，footer 从列表里拿出来，作为 Column 的最后一段固定显示。
        late final Widget list;
        if (!state.grouped && !state.selecting && visible.isNotEmpty) {
          list = ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: true),
            child: ReorderableListView(
              padding: padding,
              header: searchBar,
              // Flutter's desktop default stacks an Icons.drag_handle (the
              // two bars in the screenshot) on every item's trailing edge.
              // The original has no handle: wrap the whole card in a delayed
              // drag listener instead, so long-press reordering still works
              // on every platform without the extra glyph.
              buildDefaultDragHandles: false,
              // onReorderItem already accounts for the removed row, so the
              // index pair needs no adjustment here.
              onReorderItem: (oldIndex, newIndex) =>
                  _reorder(context, all, visible, oldIndex, newIndex),
              children: [
                for (final (index, source) in visible.indexed)
                  ReorderableDelayedDragStartListener(
                    key: ValueKey('resource-drag-${source.id}'),
                    index: index,
                    child: _card(context, source, current),
                  ),
              ],
            ),
          );
        } else {
          final children = <Widget>[
            if (searchBar != null) searchBar,
            if (visible.isEmpty)
              _NoMatchHint(query: state.query)
            else if (state.grouped)
              ..._grouped(context, visible, current)
            else
              for (final source in visible) _card(context, source, current),
          ];
          list = ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: true),
            child: ListView(padding: padding, children: children),
          );
        }

        if (footer == null) return list;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [Expanded(child: list), footer],
        );
      },
    );
  }

  /// One card, wired to whichever mode the page is in: switching the active
  /// source normally, ticking a checkbox while 多选 is on.
  Widget _card(BuildContext context, SourceInfo source, String? current) =>
      _SourceCard(
        key: ValueKey('resource-card-${source.id}'),
        source: source,
        selected: source.id == current,
        selecting: state.selecting,
        checked: state.selected.contains(source.id),
        onTap: state.selecting
            ? () => state.toggleSelected(source.id)
            : () => StoreScope.of(context).selectSource(source.id),
        onMenu: state.selecting ? null : () => showSourceMenu(context, source),
      );

  /// Moves the dragged card to the dropped card's slot and writes the new order
  /// back. Works off `all`, not the filter: dragging while a query is active
  /// still leaves the hidden sources where they were.
  ///
  /// Dragging is only offered in the flat view. In the grouped view a card's
  /// apparent neighbours belong to a different section, and "drop it here"
  /// would have no single meaning.
  void _reorder(
    BuildContext context,
    List<SourceInfo> all,
    List<SourceInfo> visible,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex == newIndex) return;
    final ids = [for (final source in all) source.id];
    final moved = visible[oldIndex].id;
    final target = visible[newIndex].id;
    final from = ids.indexOf(moved);
    final to = ids.indexOf(target);
    if (from < 0 || to < 0) return;
    ids.removeAt(from);
    ids.insert(to, moved);
    StoreScope.of(context).reorderSources(ids);
  }

  /// Groups the visible cards. A source the user put in their own group goes
  /// there; everything else falls back to its type, which is 原版
  /// 「留空按类型自动分组」. Only the first group starts expanded, matching
  /// 「默认打开第一个分组」; the rest start folded so a long list reads as a
  /// handful of rows.
  List<Widget> _grouped(
    BuildContext context,
    List<SourceInfo> visible,
    String? current,
  ) {
    final groups = <String, List<SourceInfo>>{};
    for (final source in visible) {
      final key = source.groupName.isNotEmpty
          ? source.groupName
          : source.type.sourceTypeLabel;
      groups.putIfAbsent(key, () => []).add(source);
    }
    final rows = <Widget>[];
    var first = true;
    groups.forEach((label, items) {
      // Capture per-iteration: `first` keeps mutating, and an onTap closure
      // reading the shared variable would see its *final* value (false) and
      // flip the wrong way on the first group.
      final opensFirst = first;
      final collapsed = state.isCollapsed(label, defaultCollapsed: !opensFirst);
      rows.add(
        _GroupHeader(
          key: ValueKey('resource-group-$label'),
          label: label,
          count: items.length,
          collapsed: collapsed,
          onTap: () =>
              state.toggleCollapsed(label, defaultCollapsed: !opensFirst),
        ),
      );
      if (!collapsed) {
        for (final source in items) {
          rows.add(_card(context, source, current));
        }
      }
      first = false;
    });
    return rows;
  }

  /// Name, address, type label and the sites it declared — the four things a
  /// person would search by when looking for "that one source".
  static bool _matches(SourceInfo source, String query) {
    if (source.name.toLowerCase().contains(query)) return true;
    if (source.url.toLowerCase().contains(query)) return true;
    if (source.type.sourceTypeLabel.toLowerCase().contains(query)) return true;
    final alias = sourceTypeSearchAliases[source.type];
    if (alias != null && alias.contains(query)) return true;
    for (final site in source.sites) {
      if (site.name.toLowerCase().contains(query)) return true;
    }
    return false;
  }
}

/// The inline filter row that 放大镜 opens above the list.
class _ResourceSearchBar extends StatelessWidget {
  const _ResourceSearchBar({required this.state, required this.total});

  final LcbResources state;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LcbSearchField(
        fieldKey: const ValueKey('resource-search-field'),
        clearKey: const ValueKey('resource-search-clear'),
        query: state.query,
        onChanged: state.setQuery,
        hintText: '在 $total 个资源里查找',
        autofocus: true,
      ),
    );
  }
}

/// A folded group row: label, how many sources it holds, and a chevron.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    super.key,
    required this.label,
    required this.count,
    required this.collapsed,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: RemoteGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
          child: Row(
            children: [
              AnimatedRotation(
                turns: collapsed ? 0 : 0.25,
                duration: const Duration(milliseconds: 140),
                child: Icon(
                  CupertinoIcons.chevron_right,
                  size: 13,
                  color: LcbColors.textTertiary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  fontWeight: FontWeight.w600,
                  color: LcbColors.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: LcbType.caption,
                  color: LcbColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar under the list while 多选 is on: 全选 / 已选 N / 删除.
class _SelectFooter extends StatelessWidget {
  const _SelectFooter({required this.state, required this.visibleIds});

  final LcbResources state;
  final List<String> visibleIds;

  @override
  Widget build(BuildContext context) {
    final count = state.selectedCount;
    final allPicked = visibleIds.isNotEmpty && count >= visibleIds.length;
    // 1.1.9 的多选底栏是一条浅灰圆角条，左右留 20、底部留 8，钉在窗口底边。
    // 由外层 Column 保证它不随列表内容多少上下移动。
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Container(
        key: const ValueKey('resource-select-footer'),
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: LcbColors.card,
          borderRadius: BorderRadius.circular(LcbRadius.field),
        ),
        child: Row(
          children: [
            TextButton(
              onPressed: () => allPicked
                  ? state.clearSelected()
                  : state.selectAll(visibleIds),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                allPicked ? '取消全选' : '全选',
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  color: LcbColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Text(
              '已选 $count 个',
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                color: LcbColors.textSecondary,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: count == 0 ? null : () => _confirmDelete(context),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '删除',
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  color: count == 0 ? LcbColors.textTertiary : LcbColors.sysRed,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final store = StoreScope.of(context);
    final ids = state.selected.toList();
    final ok = await showDeleteSourcesConfirm(context, ids);
    if (ok != true) return;
    await store.removeSources(ids);
    state.clearSelected();
    state.toggleSelecting();
  }
}

/// 搜索没有命中时说的话，而不是留一片空白。
class _NoMatchHint extends StatelessWidget {
  const _NoMatchHint({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.search,
            size: 28,
            color: LcbColors.textTertiary,
          ),
          const SizedBox(height: 10),
          Text(
            '没有名字、地址或站点含「$query」的资源',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: LcbType.bodyLarge,
              color: LcbColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon + tint for each source type. The original's `flutter.sources` carries a
/// `type` discriminator (`tvbox` / `cat` / `emby` / `webdav` / `alist` /
/// `mount` / `hiker` / `kazumi` / `php`); each gets a distinct glyph so the
/// list is scannable without opening a card.
extension SourceTypeStyle on String {
  IconData get sourceIcon {
    switch (this) {
      case 'cat':
        return CupertinoIcons.square_grid_2x2;
      case 'cms':
        return CupertinoIcons.globe;
      case 'emby':
        return CupertinoIcons.tv;
      case 'webdav':
      case 'alist':
      case 'mount':
        return CupertinoIcons.folder;
      case 'hiker':
      case 'kazumi':
        return CupertinoIcons.cloud;
      case 'php':
        return CupertinoIcons.gear;
      case 'py':
      case 'js':
        return CupertinoIcons.doc_text;
      case 'live':
        return CupertinoIcons.waveform_path_ecg;
      case 'jellyfin':
        return CupertinoIcons.tv;
      case 'tvbox':
      default:
        return CupertinoIcons.film;
    }
  }

  /// English label for the type, shared with the search dialog and the
  /// resource groups. Chinese names remain valid search terms.
  String get sourceTypeLabel => sourceTypeLabelOf(this);
}

/// One source card: icon + name + status line, latency and overflow on the
/// right. The selected card uses the light blue outline matching the original.
class _SourceCard extends StatelessWidget {
  const _SourceCard({
    super.key,
    required this.source,
    required this.selected,
    required this.onTap,
    required this.onMenu,
    this.selecting = false,
    this.checked = false,
  });

  final SourceInfo source;
  final bool selected;
  final VoidCallback onTap;

  /// Null while 多选 is on: the ⋯ menu would fight the checkbox for the tap.
  final VoidCallback? onMenu;

  /// 多选态：卡片左侧换成勾选框，整张卡片的点击用来勾选而不是切源。
  final bool selecting;
  final bool checked;

  /// What the card says under the name.
  ///
  /// 猫源 / py / js cards report the number of sites the config declares. A
  /// measured title count (first-screen sample) was tried and turned out to
  /// be meaningless on the card -- it is a partial count that changes with
  /// the upstream feed, so it says nothing about the source itself. Site
  /// count is stable and is what the user actually chooses from. Types with
  /// a real inventory (live channels, WebDAV/Emby libraries) keep theirs.
  String get _status {
    switch (source.type) {
      case 'live':
        // A live list has channels, not titles. Once 检测 has pulled and counted
        // it, the real number shows; a local file got its count at import time.
        if (source.channelCount > 0) {
          return '${selected ? '当前使用 · ' : ''}${source.channelCount} 个频道';
        }
        if (source.url.isEmpty) return '未设置地址';
        return selected ? '当前使用 · 待检测' : '未使用 · 待检测';
      case 'py':
        // A Python source is one file that is its own site; 检测 runs it.
        return _siteLine;
      case 'php':
        // No PHP runtime in this build, so the file is kept but never run.
        return '本地 spider 文件 · 无 PHP 运行时';
      case 'js':
        // A js source is either a local spider file or a subscription address;
        // only the latter can be booted. Either way the card shows sites.
        return _remote ? _siteLine : '本地 spider 文件 · 待宿主执行';
      case 'webdav':
        // A share has no login step to report: it either lists or it does not.
        // Folders and loose films are both "what this share has to show".
        if (source.url.isEmpty) return '未设置地址';
        if (source.movieCount > 0) {
          final prefix = selected ? '当前使用 · ' : '';
          return '$prefix${source.movieCount} 部';
        }
        if (source.showCount > 0) {
          final prefix = selected ? '当前使用 · ' : '';
          return '$prefix${source.showCount} 个目录';
        }
        return selected ? '当前使用 · 待检测' : '未使用 · 待检测';
      case 'emby':
      case 'jellyfin':
        // Logged-out and logged-in are different states, and a mount that has a
        // token but was never checked can still say whose account it is. Once
        // 检测 has read the library, the title count takes over -- the same
        // shape a 猫源 card shows.
        if (source.token.isEmpty) {
          return source.username.isEmpty
              ? '未连接 · 待登录'
              : '未连接 · ${source.username}';
        }
        if (source.movieCount > 0) {
          final prefix = selected ? '当前使用 · ' : '';
          return '$prefix${source.movieCount} 部';
        }
        if (!selected) return '已登录 · 未使用';
        return '当前使用 · 待检测';
      default:
        // Enabled sites only: a switched-off site is one the user chose not to
        // use, so counting it would overstate what this source actually does.
        return _siteLine;
    }
  }

  /// A subscription address can be booted; a local file cannot (yet).
  bool get _remote => source.url.trimLeft().toLowerCase().startsWith('http');

  /// Site count for the runnable spider types (猫源 / py / js): only sites that
  /// are switched on, i.e. the ones that take part in search and categories.
  String get _siteLine {
    final sites = source.searchableSites.length;
    // An address-only source says so even before it is selected: the user
    // just added it and needs to know why no sites appeared.
    final pending = sites == 0 && source.url.isNotEmpty;
    if (pending) {
      return selected ? '当前使用 · 待联网拉取' : '未使用 · 地址待拉取';
    }
    if (!selected) return '未使用';
    if (sites > 0) return '当前使用 · $sites 个站点';
    return selected ? '当前使用 · 待检测' : '未使用 · 待检测';
  }

  String get _latency {
    final ms = source.latencyMs;
    if (ms <= 0) return '—';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: RemoteGestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: LcbColors.card,
              borderRadius: BorderRadius.circular(
                LcbRadius.panel,
              ),
              border: Border.all(
                color: selected
                    ? const Color(0xFF6FB2FC)
                    : const Color(0xFFE2EDF7),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                if (selecting) ...[
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: checked ? LcbColors.primary : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: checked
                            ? LcbColors.primary
                            : LcbColors.controlBorder,
                        width: 1.5,
                      ),
                    ),
                    child: checked
                        ? const Icon(
                            CupertinoIcons.checkmark_alt,
                            size: 12,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                ],
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: LcbColors.dialogField,
                    borderRadius: BorderRadius.circular(LcbRadius.control),
                  ),
                  // An applied 图标包 / 本地图标 is copied per source and wins;
                  // then a bundled-pack pick; then the type glyph.
                  child: source.iconPath.isNotEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(5),
                          child: Image.file(
                            File(source.iconPath),
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => Icon(
                              source.type.sourceIcon,
                              size: 20,
                              color: LcbColors.dialogTitle,
                            ),
                          ),
                        )
                      : source.iconId.isEmpty
                      ? Icon(
                          source.type.sourceIcon,
                          size: 20,
                          color: LcbColors.dialogTitle,
                        )
                      : Padding(
                          padding: const EdgeInsets.all(5),
                          child: Image.asset(
                            'assets/app_icons/${source.iconId}.webp',
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => Icon(
                              source.type.sourceIcon,
                              size: 20,
                              color: LcbColors.dialogTitle,
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        source.name,
                        style: TextStyle(
                          fontSize: LcbType.section,
                          fontWeight: FontWeight.w700,
                          color: LcbColors.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _status,
                        style: TextStyle(
                          fontSize: LcbType.body,
                          color: selected
                              ? LcbColors.primary
                              : LcbColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  source.type.sourceTypeLabel,
                  style: TextStyle(
                    fontSize: LcbType.labelSmall,
                    fontWeight: FontWeight.w500,
                    color: LcbColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _latency,
                  style: TextStyle(
                    fontSize: LcbType.title,
                    fontWeight: FontWeight.w600,
                    color: LcbColors.sysRed,
                  ),
                ),
                // Its own hit target, otherwise the card's onTap swallows the
                // tap and the menu never opens. Hidden in 多选 -- a menu and a
                // checkbox on the same row would be ambiguous to click.
                if (onMenu != null) ...[
                  const SizedBox(width: 8),
                  RemoteGestureDetector(
                    onTap: onMenu,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      child: Icon(
                        CupertinoIcons.ellipsis,
                        size: 18,
                        color: LcbColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 1.1.9 把 收藏 / 历史 合并成侧栏「我的」，页头三标签共用同一张壳。
/// 三个正文都读真实数据：历史来自 `flutter.history`，收藏来自
/// `flutter.favorites`，追剧走真实 Trakt / Bangumi 账号与短剧追更。
class MinePage extends StatelessWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final tab = StoreScope.of(context).mineTab;
    if (tab == lcbMineTabHistory) return const HistoryPage();
    if (tab == lcbMineTabFollow) return const FollowCalendarPage();
    return const FavoritesPage();
  }
}

/// 收藏正文：folder filter row（「全部 N」 + 每个文件夹一枚胶囊）+ 海报网格。
class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);

    final folders = store.favoriteFolders;
    final allFavorites = store.favorites;
    final query = store.favoritesQuery.trim();
    final visible = query.isEmpty
        ? store.visibleFavorites
        : store.visibleFavorites.where((e) => e.title.contains(query)).toList();

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
      // Only a genuinely empty collection replaces the whole page. An empty
      // folder/search result must keep the chips so the user can get back.
      child: allFavorites.isEmpty
          ? Center(
              child: Transform.translate(
                offset: const Offset(0, -13),
                child: const _EmptyHint(
                  icon: CupertinoIcons.heart,
                  title: '还没有收藏影片',
                  subtitle: '在影片详情页点收藏后会放到这里',
                ),
              ),
            )
          : _FavoritesBody(
              folders: folders,
              favorites: visible,
              allFavorites: allFavorites,
              total: allFavorites.length,
              selectedFolderId: store.favoriteFolderId,
              onFolderSelected: store.setFavoriteFolder,
              searchOpen: store.favoritesSearchOpen,
              query: store.favoritesQuery,
              onQuery: store.setFavoritesQuery,
            ),
    );
  }
}

/// The favourites body: a folder filter row on top, then the poster grid.
class _FavoritesBody extends StatelessWidget {
  const _FavoritesBody({
    required this.folders,
    required this.favorites,
    required this.allFavorites,
    required this.total,
    required this.selectedFolderId,
    required this.onFolderSelected,
    required this.searchOpen,
    required this.query,
    required this.onQuery,
  });

  final List<FavoriteFolder> folders;
  final List<FavoriteEntry> favorites;

  /// Unfiltered collection. Folder chips must keep showing real counts even
  /// while another folder or a search query is active.
  final List<FavoriteEntry> allFavorites;
  final int total;
  final String? selectedFolderId;
  final ValueChanged<String?> onFolderSelected;
  final bool searchOpen;
  final String query;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    final pad = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
    String? folderName;
    for (final folder in folders) {
      if (folder.id == selectedFolderId) {
        folderName = folder.name;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (searchOpen)
          Padding(
            key: const ValueKey('favorites-search-pad'),
            // 搜索框与胶囊统一 12px 顶部留白，胶囊不再紧贴搜索框。
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 0),
            child: _FavoritesSearchBar(query: query, onQuery: onQuery),
          ),
        Padding(
          key: const ValueKey('favorites-chips-pad'),
          // Keep the chips on the same 40px gutter as the 历史/收藏/追剧 tabs.
          // 顶部统一 12px：搜索开关切换时胶囊不跳动，也不贴着搜索框。
          // 12px total chip-to-poster gap: 8 here + 4 grid top below.
          padding: EdgeInsets.fromLTRB(pad, 12, pad, 8),
          child: _FolderFilterRow(
            folders: folders,
            allFavorites: allFavorites,
            total: total,
            selectedFolderId: selectedFolderId,
            onSelected: onFolderSelected,
          ),
        ),
        Expanded(
          child: favorites.isEmpty
              ? _FavoritesEmpty(
                  folderName: folderName,
                  query: query,
                  onReset: () {
                    onQuery('');
                    onFolderSelected(null);
                  },
                )
              : _FavoritesGrid(entries: favorites),
        ),
      ],
    );
  }
}

/// Inline filter row opened by the favourites header's 放大镜. Shares the
/// resource page's search-chrome (filled rounded tile, tinted magnifier,
/// borderless dense field) so the two pages read as one control family.
class _FavoritesSearchBar extends StatelessWidget {
  const _FavoritesSearchBar({required this.query, required this.onQuery});

  final String query;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    return LcbSearchField(
      fieldKey: const ValueKey('favorites-search-field'),
      clearKey: const ValueKey('favorites-search-clear'),
      query: query,
      onChanged: onQuery,
      hintText: '在收藏中查找',
      autofocus: true,
    );
  }
}

/// Empty result inside an otherwise populated collection. The filter row stays
/// mounted so a user who taps an empty folder can always get back to 全部.
class _FavoritesEmpty extends StatelessWidget {
  const _FavoritesEmpty({
    this.folderName,
    required this.query,
    required this.onReset,
  });

  final String? folderName;
  final String query;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final searching = query.trim().isNotEmpty;
    final title = searching
        ? '没有找到匹配的收藏'
        : folderName != null
            ? '「$folderName」还是空的'
            : '还没有收藏影片';
    final subtitle = searching
        ? '换个关键词，或清除筛选查看全部收藏。'
        : folderName != null
            ? '这部影片还没放进这个分组。点「全部」能看到未分组的收藏。'
            : '在影片详情页点收藏后会放到这里';
    return Center(
      child: Transform.translate(
        offset: const Offset(0, -13),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _EmptyHint(
              icon: CupertinoIcons.heart,
              title: title,
              subtitle: subtitle,
            ),
            if (searching || folderName != null) ...[
              const SizedBox(height: 16),
              RemoteGestureDetector(
                onTap: onReset,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: LcbColors.primaryDim,
                    borderRadius: BorderRadius.circular(LcbRadius.sheet),
                  ),
                  child: const Text(
                    '查看全部',
                    style: TextStyle(fontSize: LcbType.bodyLarge, color: Colors.white),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Horizontal row of folder chips: 「全部 N」 then one chip per folder.
class _FolderFilterRow extends StatelessWidget {
  const _FolderFilterRow({
    required this.folders,
    required this.allFavorites,
    required this.total,
    required this.selectedFolderId,
    required this.onSelected,
  });

  final List<FavoriteFolder> folders;
  final List<FavoriteEntry> allFavorites;
  final int total;
  final String? selectedFolderId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FolderChip(
            label: '全部',
            count: total,
            selected: selectedFolderId == null,
            onTap: () => onSelected(null),
          ),
          for (final folder in folders)
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: _FolderChip(
                label: folder.name,
                count: allFavorites
                    .where((e) => e.folderId == folder.id)
                    .length,
                selected: selectedFolderId == folder.id,
                onTap: () => onSelected(folder.id),
              ),
            ),
        ],
      ),
    );
  }
}

/// A single filter chip. 1.1.9 gives both states a capsule: selected is the
/// purple fill with white text, unselected is the same capsule in #F6F6F8
/// with dark text. Both carry a trailing count.
class _FolderChip extends StatelessWidget {
  const _FolderChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = selected ? Colors.white : LcbColors.text;
    return RemoteGestureDetector(
      onTap: onTap,
      child: Container(
        // 1.1.9 chip: 36px tall, 14px leading / 16px trailing inset.
        padding: const EdgeInsets.fromLTRB(14, 7, 16, 7),
        decoration: BoxDecoration(
          color: selected ? LcbColors.primaryDim : LcbColors.card,
          borderRadius: BorderRadius.circular(LcbRadius.sheet),
        ),
        child: Text(
          '$label $count',
          style: TextStyle(
            fontSize: LcbType.subtitle,
            fontWeight: FontWeight.w500,
            color: textColor,
          ),
        ),
      ),
    );
  }
}

/// 收藏卡片 ⋯ 的 1.1.9 弹框：标题是影片名，浅灰选项区列出「移动到"XX"」
/// （每个其它收藏夹一行）与红色「取消收藏」，复用通用白色选择框外壳。
Future<void> _showFavoriteMenu(
  BuildContext context,
  FavoriteEntry entry,
) async {
  final store = StoreScope.of(context);
  final options = <LcbChoiceOption<String>>[
    for (final folder in store.favoriteFolders)
      if (folder.id != entry.folderId)
        (
          value: 'move:${folder.id}',
          label: '移动到“${folder.name}”',
          hint: null,
        ),
    (value: 'remove', label: '取消收藏', hint: null),
  ];
  final picked = await showLcbChoiceDialog<String>(
    context: context,
    title: entry.title,
    options: options,
    isCurrent: (_) => false,
    showCheck: false,
    dangerValue: 'remove',
  );
  if (picked == 'remove') {
    await store.toggleFavorite(entry);
  } else if (picked != null && picked.startsWith('move:')) {
    await store.moveFavoriteToFolder(entry.key, picked.substring(5));
  }
}

/// Responsive poster grid for the favourites page, reusing the home poster
/// card. 1.1.9 renders a 163x245 poster (x264..426, y122..366 at 1344x851);
/// home rails keep their wider 196px card, so this width is local to 收藏.
class _FavoritesGrid extends StatelessWidget {
  const _FavoritesGrid({required this.entries});

  static const posterWidth = 163.0;

  final List<FavoriteEntry> entries;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gutter = LcbMetrics.posterGap;
        final pad = LcbMetrics.pagePaddingFor(constraints.maxWidth);
        final columns =
            ((constraints.maxWidth - pad * 2 + gutter) /
                    (posterWidth + gutter))
                .floor()
                .clamp(3, 8);

        // Keep the left gutter aligned with the page; spend the leftover width
        // on the right so each cell is exactly the measured 163px. Narrow
        // phones fall back to evenly stretched cells instead of overflowing.
        final gridWidth = columns * posterWidth + (columns - 1) * gutter;
        final rightPad = constraints.maxWidth - pad - gridWidth;
        final fixed = rightPad >= 0;
        final cellWidth = fixed
            ? posterWidth
            : (constraints.maxWidth - pad * 2 - gutter * (columns - 1)) /
                columns;
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            pad,
            4,
            fixed ? rightPad : pad,
            40,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 24,
            crossAxisSpacing: gutter,
            // PosterCard = poster (width*1.5) + 10 gap + one title line.
            // The title is a fixed 20px line; 2 extra pixels of headroom keep
            // the Column from overflowing regardless of the test font.
            mainAxisExtent: cellWidth * 1.5 + 32,
          ),
          itemCount: entries.length,
          itemBuilder: (_, i) {
            final entry = entries[i];
            final item = entry.toMediaItem();
            return PosterCard(
              item: item,
              width: cellWidth,
              onTap: () => LcbDetailScope.openOf(context, item),
              onMore: (_) => _showFavoriteMenu(context, entry),
            );
          },
        );
      },
    );
  }
}

/// 历史页：观看记录。默认是一行一卡的紧凑列表；页头「网格」按钮切到海报网格，
/// 两者都读同一份 `flutter.history`，不是两套假数据。批量选择时固定回列表，
/// 让「已选 N / 全选 / 删除 / 完成」始终有明确的行可点。
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final entries = store.history;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (entries.isEmpty) {
          return const Center(
            child: _EmptyHint(
              icon: CupertinoIcons.clock,
              title: '还没有观看记录',
              subtitle: '看过的影片会自动记在这里',
            ),
          );
        }
        if (store.historyGrid && !store.historySelecting) {
          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(scrollbars: true),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final pad = LcbMetrics.pagePaddingFor(constraints.maxWidth);
                const gutter = LcbMetrics.posterGap;
                const cellWidth = 121.0;
                final usable = constraints.maxWidth - pad * 2;
                // 原版历史网格是固定窄卡，宽窗口只增加列数，不把卡片撑大。
                final columns = ((usable + gutter) / (cellWidth + gutter))
                    .floor()
                    .clamp(2, 12);
                return GridView.builder(
                  padding: EdgeInsets.fromLTRB(pad, 17, pad, 40),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 24,
                    crossAxisSpacing: gutter,
                    mainAxisExtent: cellWidth * 1.5 + 52,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (_, i) => _HistoryGridCard(
                    entry: entries[i],
                    width: cellWidth,
                  ),
                );
              },
            ),
          );
        }
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pad = LcbMetrics.pagePaddingFor(constraints.maxWidth);
              // On a phone each row fills the content column, the same width a
              // 资源 page source card gets. Desktop keeps the original 347px
              // card so the two-column wrap is unchanged.
              final rowWidth = constraints.maxWidth < 600
                  ? constraints.maxWidth - pad * 2
                  : 347.0;
              return Padding(
                padding: EdgeInsets.fromLTRB(pad, 17, pad, 40),
                child: Wrap(
                  spacing: 20,
                  runSpacing: 12,
                  children: [
                    for (final entry in entries)
                      _HistoryRow(entry: entry, width: rowWidth),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// 历史网格态的一张卡：原版在海报下只写剧名与当前集数，不重复进度条。
class _HistoryGridCard extends StatelessWidget {
  const _HistoryGridCard({required this.entry, required this.width});

  final HistoryEntry entry;
  final double width;

  @override
  Widget build(BuildContext context) {
    void openDetail() => LcbDetailScope.openOf(
      context,
      entry.toMediaItem(),
      episodeIndex: entry.episodeIndex,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: RemoteGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: openDetail,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(LcbRadius.sm),
                child: SizedBox(
                  width: width,
                  height: width * 1.5,
                  child: PosterArt(
                    seed: entry.title.hashCode,
                    image: entry.poster,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  fontWeight: FontWeight.w600,
                  color: LcbColors.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                entry.episode,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: LcbType.caption,
                  color: LcbColors.settingsQuiet,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Widgets
// ---------------------------------------------------------------------------

/// Centred empty state shared by the list pages. The original renders a bare
/// outline glyph in the sidebar-label grey with no tinted background chip.
class _EmptyHint extends StatelessWidget {
  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Only the resources page needs a filled call-to-action; the other empty
  /// hints stay quiet and keep their existing footprint.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    // Long subtitles used to run to the very edge of the phone screen. The
    // regular phone gutter (16) still reads too tight here, so empty states
    // get at least 32 while wider layouts keep their usual page padding.
    final pageGutter = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
    final gutter = pageGutter < 32 ? 32.0 : pageGutter;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 54, color: LcbColors.sidebarLabel),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(
              fontFamily: LcbText.body,
              fontSize: LcbType.heading,
              fontWeight: FontWeight.w600,
              color: LcbColors.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: LcbType.title,
              height: 1.6,
              color: LcbColors.settingsQuiet,
            ),
          ),
          if (onAction != null) ...[
            const SizedBox(height: 28),
            SizedBox(
              width: 212,
              height: 50,
              child: FilledButton(
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: LcbColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: LcbRadius.pill(50),
                  ),
                ),
                child: LText(
                  actionLabel ?? '添加资源',
                  style: const TextStyle(
                    fontSize: LcbType.section,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One watch-history row: thumbnail, title, episode + progress line, a source
/// + time line, and a play button on the right. Hovering the card reveals a
/// delete button in its top-right corner.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry, this.width = 347});

  final HistoryEntry entry;

  /// Row width. On a phone the caller passes the full content width (same as a
  /// resource card); desktop keeps the original 347px for the two-column wrap.
  final double width;

  String get _progressLabel {
    final pct = (entry.progress * 100).round();
    return '看到 $pct%';
  }

  String _timeSourceLabel(AppStore store) {
    final days = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(entry.updatedAt))
        .inDays;
    final time = days <= 0
        ? '今天'
        : days == 1
        ? '昨天'
        : '$days 天前';
    final src = store.siteNameOf(
      entry.sourceId,
      entry.siteKey,
      fallback: entry.sourceName ?? '猫源',
    );
    return '$time · $src';
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final selected = store.selectedHistoryKeys.contains(entry.key);
    void openDetail() => LcbDetailScope.openOf(
      context,
      entry.toMediaItem(),
      episodeIndex: entry.episodeIndex,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: RemoteGestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTap: () => store.enterHistorySelection(entry.key),
        // Touch has no right-click: long-press a row enters the same batch
        // selection mode with that row pre-picked, then normal taps toggle.
        onLongPress: () => store.enterHistorySelection(entry.key),
        onTap: () {
          if (store.historySelecting) {
            store.toggleHistorySelection(entry.key);
          } else {
            openDetail();
          }
        },
        child: Container(
          width: width,
          height: 104,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: LcbColors.card,
            borderRadius: BorderRadius.circular(LcbRadius.card),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(LcbRadius.sm),
                child: SizedBox(
                  width: 64,
                  height: 80,
                  child: PosterArt(
                    seed: entry.title.hashCode,
                    image: entry.poster,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.section,
                        fontWeight: FontWeight.w600,
                        color: LcbColors.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${entry.episode} · $_progressLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.body,
                        color: LcbColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 2,
                      decoration: BoxDecoration(
                        color: const Color(0x33FFFFFF),
                        borderRadius: BorderRadius.circular(LcbRadius.hairline),
                      ),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: entry.progress.clamp(0.0, 1.0),
                        child: ColoredBox(color: LcbColors.primaryDim),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _timeSourceLabel(store),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.body,
                        color: LcbColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (store.historySelecting)
                Icon(
                  selected
                      ? CupertinoIcons.check_mark_circled_solid
                      : CupertinoIcons.circle,
                  size: 22,
                  color: selected
                      ? LcbColors.primaryDim
                      : LcbColors.textTertiary,
                )
              else
                _PlayButton(onTap: openDetail),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RemoteGestureDetector(
      onTap: onTap,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: LcbColors.primaryDim,
          shape: BoxShape.circle,
        ),
        child: const Icon(
          CupertinoIcons.play_fill,
          size: 12,
          color: Colors.white,
        ),
      ),
    );
  }
}
