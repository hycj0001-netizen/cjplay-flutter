import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/detail_nav.dart';
import '../../core/platform_info.dart';
import '../../core/search_state.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/ai/title_clean_display.dart';
import '../../services/search.dart';
import '../../services/store.dart';
import '../widgets/media_card.dart';
import '../widgets/outline_grid_fab.dart';
import '../widgets/search_sources_dialog.dart';
import '../widgets/remote_focusable.dart';

/// The 搜索 page rendered into the content column while [LcbSearch.open] holds.
///
/// Three states, matching the original: nothing typed (explainer), typed but not
/// committed (suggestion drop-down), committed (per-site chip row + result rows).
class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: _states(context)),
        Positioned(
          right: 24,
          bottom: 24,
          child: LcbOutlineGridFab(
            buttonKey: const ValueKey('search-sources-fab'),
            onTap: () => showSearchSourcesSheet(context),
          ),
        ),
      ],
    );
  }

  Widget _states(BuildContext context) {
    final search = LcbSearchScope.of(context);
    if (search.query.trim().isEmpty) return const _SearchEmpty();

    if (!search.submitted) {
      return _SuggestionPanel(suggestions: search.suggestions);
    }

    if (!search.anySource) return const _NoSourceNote();

    final outcome = search.outcome;
    if (search.loading && outcome.isEmpty) return const _SearchLoading();
    // "No results" only means something if the query could reach a site. Without
    // the cat host it never left the machine, and saying the sites found nothing
    // would blame the source for a missing component.
    if (!search.canSearch) {
      return _SearchUnavailable(reason: search.searchUnavailableReason);
    }
    if (outcome.isEmpty) return const _SearchNoResults();

    return _Results(search: search, outcome: outcome);
  }
}

/// Shown when every source was removed with 取消选择"全部": there is nothing left
/// to fan the query out to, so the results page says so instead of pretending
/// the query found nothing.
class _NoSourceNote extends StatelessWidget {
  const _NoSourceNote();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: _bodyPadding,
      child: _CenteredNote(
        icon: CupertinoIcons.tray_2,
        title: '未选择搜索源',
        subtitle: '点右下角按钮挑一个源，然后重新搜索。',
      ),
    );
  }
}

/// Body padding shared by every search state: the original starts its content at
/// 240 screen -- 16 past the 224px sidebar -- and stops 17 short of the window.
const EdgeInsets _bodyPadding = EdgeInsets.only(left: 16, right: 17);

class _SearchEmpty extends StatelessWidget {
  const _SearchEmpty();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final history = store.searchHistory;
    if (history.isEmpty) {
      return const Padding(
        padding: _bodyPadding,
        child: _CenteredNote(
          icon: CupertinoIcons.search,
          title: '搜索影视',
          subtitle: '会同时搜索影视源里的全部站点，结果按平台分组。',
        ),
      );
    }
    return _SearchHistory(words: history, store: store);
  }
}

/// 搜索框没输入时显示的「搜索历史」区，对齐 1.1.9 实机截图：
/// 标题左上、「清空」右上，灰底胶囊词条，下面一行「长按可删除单条」。
///
/// 点胶囊把词填回搜索框并立刻提交；长按胶囊删掉这一条。历史只来自真实
/// 提交过的词（[AppStore.searchHistory]），没有占位词。
class _SearchHistory extends StatelessWidget {
  const _SearchHistory({required this.words, required this.store});

  final List<String> words;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final search = LcbSearchScope.of(context);
    return Padding(
      padding: _bodyPadding.copyWith(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '搜索历史',
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  fontWeight: FontWeight.w600,
                  height: 1.0,
                  color: LcbColors.textTitle,
                ),
              ),
              const Spacer(),
              ClickGestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => store.clearSearchHistory(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    '清空',
                    style: TextStyle(
                      fontSize: LcbType.title,
                      height: 1.0,
                      color: LcbColors.primaryDim,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in words)
                _HistoryChip(
                  label: word,
                  onTap: () => search.pickSuggestion(word),
                  onLongPress: () => store.removeSearchHistory(word),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            '长按可删除单条',
            style: TextStyle(
              fontSize: LcbType.caption,
              height: 1.0,
              color: LcbColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个历史词胶囊。浅灰圆角底、深灰小字，长按删除。
class _HistoryChip extends StatelessWidget {
  const _HistoryChip({
    required this.label,
    required this.onTap,
    required this.onLongPress,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return ClickGestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: LcbColors.card,
          borderRadius: BorderRadius.circular(LcbRadius.sheet),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: LcbType.title,
            height: 1.0,
            color: LcbColors.text,
          ),
        ),
      ),
    );
  }
}

/// Shown when a committed query comes back with nothing. The original's copy for
/// this state was not captured, so the wording here is ours.
class _SearchNoResults extends StatelessWidget {
  const _SearchNoResults();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: _bodyPadding,
      child: _CenteredNote(
        icon: CupertinoIcons.search,
        title: '没有找到相关影视',
        subtitle: '换个关键词，或关闭「严格」再试一次。',
      ),
    );
  }
}

/// Shown while the fan-out is in flight and no site has answered yet. Holds the
/// page empty on purpose: a fixture row here would look like a real hit.
class _SearchLoading extends StatelessWidget {
  const _SearchLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: _bodyPadding,
      child: _CenteredNote(
        icon: CupertinoIcons.search,
        title: '正在搜索',
        subtitle: '正在向全部站点发起搜索…',
      ),
    );
  }
}

/// Shown when the query had nowhere to go. The wording follows the real cause:
/// an IPTV list never had a keyword search, an empty VOD source has no site to
/// ask, and only a genuinely missing cat host is reported as a missing runtime.
class _SearchUnavailable extends StatelessWidget {
  const _SearchUnavailable({required this.reason});

  final SearchUnavailableReason reason;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _bodyPadding,
      child: _CenteredNote(
        icon: CupertinoIcons.exclamationmark_circle,
        title: reason.title,
        subtitle: reason.subtitle,
      ),
    );
  }
}

/// The magnifier + headline + caption block, centred in the content column.
///
/// Measured at 1920x1040: the glyph inked 42x43, 28px down to a headline whose
/// ink is 20px, 15px down to a 13px caption. CupertinoIcons.search only inks
/// about 80% of its box, so the box is 53 to land the same 42px glyph.
class _CenteredNote extends StatelessWidget {
  const _CenteredNote({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 53, color: LcbColors.sidebarLabel),
          const SizedBox(height: 22),
          Text(
            title,
            style: TextStyle(
              fontSize: LcbType.display,
              fontWeight: FontWeight.w600,
              height: 1.0,
              color: LcbColors.text,
            ),
          ),
          const SizedBox(height: 15),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: LcbType.title,
              height: 1.0,
              color: LcbColors.settingsQuiet,
            ),
          ),
        ],
      ),
    );
  }
}

/// The drop-down under the field: one 42px row per suggestion.
class _SuggestionPanel extends StatelessWidget {
  const _SuggestionPanel({required this.suggestions});

  final List<String> suggestions;

  @override
  Widget build(BuildContext context) {
    final search = LcbSearchScope.of(context);
    if (suggestions.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 17, top: 6),
      child: Align(
        alignment: Alignment.topLeft,
        child: Container(
          decoration: BoxDecoration(
            color: LcbColors.card,
            borderRadius: BorderRadius.circular(LcbRadius.card),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(LcbRadius.card),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final suggestion in suggestions)
                  _SuggestionRow(
                    label: suggestion,
                    onTap: () => search.pickSuggestion(suggestion),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatefulWidget {
  const _SuggestionRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_SuggestionRow> createState() => _SuggestionRowState();
}

class _SuggestionRowState extends State<_SuggestionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 42,
          padding: const EdgeInsets.only(left: 18),
          color: _hover ? LcbColors.hover : Colors.transparent,
          // The original's glyphs sit ~5px below the row's centre -- its line
          // box carries more leading than a height:1.0 TextStyle does here.
          child: Transform.translate(
            offset: const Offset(0, 5),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.search,
                  size: 13,
                  color: LcbColors.sidebarLabel,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: LcbType.bodyLarge,
                      height: 1.0,
                      color: LcbColors.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chip row plus the grouped result rows.
class _Results extends StatelessWidget {
  const _Results({required this.search, required this.outcome});

  final LcbSearch search;
  final SearchOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final hits = search.visibleHits;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 17, top: 11),
          child: _SiteChips(search: search, outcome: outcome),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: search.grid
              ? _ResultGrid(hits: hits)
              : ListView.separated(
                  padding: const EdgeInsets.only(
                    left: 16,
                    right: 17,
                    bottom: 24,
                  ),
                  itemCount: hits.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _ResultCard(hit: hits[i]),
                ),
        ),
      ],
    );
  }
}

/// 搜索结果的海报宫格。
///
/// 列数按可用宽度算：桌面一行排满，手机自动收成两列。卡片沿用首页/分类页的
/// [PosterCard]，只在海报底部叠一个站点标签——搜索结果是跨站点混排的，不标
/// 来源就分不清哪张来自哪个站点。
class _ResultGrid extends StatelessWidget {
  const _ResultGrid({required this.hits});

  final List<SearchHit> hits;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 与分类页同一套量法：175 宽海报、11 间距、左右 16/17 内边距。
        const left = 16.0;
        const right = 17.0;
        const gap = 11.0;
        const target = 175.0;
        final available = constraints.maxWidth - left - right;
        final columns = math.max(
          2,
          ((available + gap) / (target + gap)).round(),
        );
        final width = (available - gap * (columns - 1)) / columns;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(left, 0, right, 24),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: 24,
            // 3:2 海报 + 标题槽，和 PosterCard 的实际高度一致。
            childAspectRatio: width / (width * 3 / 2 + 30),
          ),
          itemCount: hits.length,
          itemBuilder: (context, i) {
            final hit = hits[i];
            return PosterCard(
              item: hit.item,
              width: width,
              onTap: () => LcbDetailScope.openOf(context, hit.item),
              overlay: _SearchSiteOverlay(site: hit.site),
            );
          },
        );
      },
    );
  }
}

/// 海报底部的站点小标签，压一层渐变保证白字在亮海报上也读得清。
class _SearchSiteOverlay extends StatelessWidget {
  const _SearchSiteOverlay({required this.site});

  final String site;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 6),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xB3000000)],
        ),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0x99000000),
            borderRadius: BorderRadius.circular(LcbRadius.xs),
          ),
          child: Text(
            site,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: LcbType.labelSmall,
              height: 1.0,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// 折叠态一行最多能显示几个站点 chip（不含「全部」）。
///
/// [chipWidths] 第一个是「全部」的宽度，其后是每个站点 chip 的宽度；
/// [tailWidth] 按隐藏个数算出「还有 N 个站点」的宽度。逐个试从全部显示
/// 到一个不显示，取第一个连尾标一起塞得进 [maxWidth] 的方案。站点数很少，
/// O(n²) 无所谓，但每个候选都自洽（尾标宽度跟着 hidden 变），不会像
/// 先定死 8 个那样在最宽的屏幕上也留半行空白、在窄屏又挤出第二行。
int fitSiteChipsInRow({
  required double maxWidth,
  required List<double> chipWidths,
  required int siteCount,
  required double Function(int hidden) tailWidth,
}) {
  const gap = 9.0;
  if (chipWidths.isEmpty) return 0;
  for (var shown = siteCount; shown >= 0; shown--) {
    final hidden = siteCount - shown;
    var used = chipWidths.first; // 「全部」永远显示
    for (var i = 0; i < shown && i + 1 < chipWidths.length; i++) {
      used += gap + chipWidths[i + 1];
    }
    if (hidden > 0) used += gap + tailWidth(hidden);
    if (used <= maxWidth) return shown;
  }
  return 0;
}

/// 按 [style] 量一段文字的渲染宽度，用于算出一行放得下几个 chip。
double measureTextWidth(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  return painter.width;
}

/// 全部 N, then one chip per site, then the 还有 N 个站点 tail and the expand
/// button on the right.
class _SiteChips extends StatelessWidget {
  const _SiteChips({required this.search, required this.outcome});

  final LcbSearch search;
  final SearchOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final allSites = outcome.sites;
    // 单列布局本身就是纵向滚动，不需要折叠；顶部横排默认严格一行，按宽度
    // 算能放几个，其余收进「还有 N 个站点」。展开才换行显示全部。
    // 手机上没有左侧栏，历史设置里的 single 也不再生效，始终用顶部横排。
    final single = !lcbIsMobilePlatform &&
        StoreScope.of(context).settings.platformListLayout == 'single';

    // 测量样式和 _Chip / _OverflowLabel 的渲染保持一致：
    // chip 宽 = 左右 padding 32 + 标签 + 间隔 5 + 数字；尾标 = 图标 13 + 间隔 8 + 文字。
    const chipStyle = TextStyle(
      fontSize: LcbType.bodyLarge,
      fontWeight: FontWeight.w600,
      height: 1.0,
    );
    const tailStyle = TextStyle(fontSize: LcbType.bodyLarge, height: 1.0);
    double chipWidth(String label, int count) =>
        32 +
        measureTextWidth(label, chipStyle) +
        5 +
        measureTextWidth('$count', chipStyle);
    double tailWidth(int hidden) =>
        13 + 8 + measureTextWidth('还有 $hidden 个站点', tailStyle);

    Widget chip(SearchSiteSummary? site) => _Chip(
          key: ValueKey('site-chip-${site?.site ?? 'all'}'),
          label: site?.site ?? '全部',
          count: site?.count ?? outcome.total,
          selected: site == null ? search.site == null : search.site == site.site,
          onTap: () => search.selectSite(site?.site),
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        // 右侧展开按钮 36 + 间距 12 也算进这一行，chips 区可用宽度要扣掉。
        const expandWidth = 36.0;
        const expandGap = 12.0;
        final showExpandAffordance = !single && allSites.isNotEmpty;
        // 留 24px 安全余量：中文字形在 TextPainter 与真实 Text 之间有
        // 每 chip 约 0.5px 的度量差，站点多时会累积成 10px+ 溢出条纹。
        // 24px 最多少显示一个 chip，视觉无感，但能稳定杜绝溢出。
        const safety = 24.0;
        final chipsMaxWidth = constraints.maxWidth -
            (showExpandAffordance ? expandWidth + expandGap : 0) -
            safety;

        final chipWidths = [
          chipWidth('全部', outcome.total),
          for (final site in allSites) chipWidth(site.site, site.count),
        ];
        final shownCount = fitSiteChipsInRow(
          maxWidth: chipsMaxWidth,
          chipWidths: chipWidths,
          siteCount: allSites.length,
          tailWidth: tailWidth,
        );
        final hidden = allSites.length - shownCount;
        final folded = !single && !search.expanded;

        final chips = <Widget>[chip(null)];
        if (single || search.expanded) {
          for (final site in allSites) {
            chips.add(chip(site));
          }
        } else {
          for (final site in allSites.take(shownCount)) {
            chips.add(chip(site));
          }
        }

        Widget chipsArea;
        if (single) {
          chipsArea = ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final c in chips)
                    Padding(padding: const EdgeInsets.only(bottom: 7), child: c),
                ],
              ),
            ),
          );
        } else if (search.expanded) {
          chipsArea = Wrap(
            spacing: 9,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: chips,
          );
        } else {
          // 折叠态：严格一行，超出的收进尾标，绝不折行或横向滚动。
          chipsArea = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < chips.length; i++) ...[
                if (i > 0) const SizedBox(width: 9),
                chips[i],
              ],
              if (hidden > 0) ...[
                const SizedBox(width: 9),
                _OverflowLabel(hidden: hidden),
              ],
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: chipsArea),
            const SizedBox(width: 12),
            if (showExpandAffordance && (folded ? hidden > 0 : true))
              _ExpandButton(
                key: const ValueKey('site-expand-toggle'),
                expanded: search.expanded,
                onTap: search.toggleExpanded,
              ),
          ],
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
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
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ClickGestureDetector(
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? LcbColors.primaryDim : LcbColors.card,
            borderRadius: BorderRadius.circular(LcbRadius.sheet),
          ),
          // Center(widthFactor: 1) keeps the chip hugging its label: a plain
          // `alignment:` on the Container would stretch it across the row, which
          // in the expanded Wrap makes every site occupy a full line.
          child: Center(
            widthFactor: 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: LcbType.bodyLarge,
                    fontWeight: FontWeight.w600,
                    height: 1.0,
                    color: selected ? Colors.white : LcbColors.text,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: LcbType.bodyLarge,
                    fontWeight: FontWeight.w600,
                    height: 1.0,
                    color: selected ? Colors.white : LcbColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The  ✳ 还有 N 个站点 tail.
class _OverflowLabel extends StatelessWidget {
  const _OverflowLabel({required this.hidden});

  final int hidden;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          CupertinoIcons.sparkles,
          size: 13,
          color: LcbColors.textTertiary,
        ),
        const SizedBox(width: 8),
        Text(
          '还有 $hidden 个站点',
          style: TextStyle(
            fontSize: LcbType.bodyLarge,
            height: 1.0,
            color: LcbColors.settingsQuiet,
          ),
        ),
      ],
    );
  }
}

/// The 36px circular chevron on the right of the chip row. Tapping it toggles
/// between the collapsed (first 8 sites + 还有 N 个站点) and expanded (all
/// sites) layout.
class _ExpandButton extends StatelessWidget {
  const _ExpandButton({super.key, required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ClickGestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: LcbColors.card,
            shape: BoxShape.circle,
          ),
          child: Icon(
            expanded ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
            size: 12,
            color: LcbColors.text,
          ),
        ),
      ),
    );
  }
}

/// One result row: 60x90 poster, three text lines, trailing chevron.
class _ResultCard extends StatefulWidget {
  const _ResultCard({required this.hit});

  final SearchHit hit;

  @override
  State<_ResultCard> createState() => _ResultCardState();
}

class _ResultCardState extends State<_ResultCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final hit = widget.hit;
    final MediaItem item = hit.item;
    final title = TitleCleanDisplay.searchTitle(
      StoreScope.of(context).settings,
      item.title,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        onTap: () => LcbDetailScope.openOf(context, item),
        child: Container(
          height: 108,
          padding: const EdgeInsets.only(left: 10, right: 12),
          decoration: BoxDecoration(
            color: _hover ? LcbColors.hover : LcbColors.card,
            borderRadius: BorderRadius.circular(LcbRadius.card),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(LcbRadius.sm),
                child: SizedBox(
                  width: 60,
                  height: 90,
                  child: _Poster(item: item),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                // Fixed 108px card, so the three lines are placed from the top
                // instead of centred: measured 19 / 47 / 71 from the card edge.
                child: Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: LcbType.section,
                          fontWeight: FontWeight.w600,
                          height: 1.0,
                          color: LcbColors.text,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        hit.remarks,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: LcbType.body,
                          height: 1.0,
                          color: LcbColors.settingsQuiet,
                        ),
                      ),
                      const SizedBox(height: 13),
                      _SiteTag(site: hit.site),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 15,
                color: LcbColors.chevron,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    if (image == null) {
      return _fallback();
    }
    final isNetwork =
        image.startsWith('http://') || image.startsWith('https://');
    if (isNetwork) {
      return Image.network(
        image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : _fallback(),
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }
    return Image.asset(
      image,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => _fallback(),
    );
  }

  Widget _fallback() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          LcbColors.primaryContainer,
          LcbColors.primaryContainer.withValues(alpha: 0.4),
        ],
      ),
    ),
  );
}

/// The site pill under a result's remarks. Names arrive already prefixed
/// (`「盘」玩偶`, `「直」荐片`), so it must not add a tag of its own.
class _SiteTag extends StatelessWidget {
  const _SiteTag({required this.site});

  final String site;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: LcbColors.primaryContainer,
        borderRadius: BorderRadius.circular(LcbRadius.chip),
      ),
      // widthFactor keeps the pill hugging its text: a plain `alignment:` on the
      // Container would stretch it across the whole row instead.
      child: Center(
        widthFactor: 1,
        child: Text(
          site,
          style: TextStyle(
            fontSize: LcbType.labelSmall,
            height: 1.0,
            color: LcbColors.primaryDim,
          ),
        ),
      ),
    );
  }
}
