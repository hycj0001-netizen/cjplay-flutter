import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/search_state.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import 'shell_bottom_nav.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

/// 搜索哪些资源 -- the source picker behind the header's grid glyph and the
/// circular button in the bottom-right corner.
///
/// Measured at 1920x1040: a 558x561 sheet whose centre lands on the content
/// column (1072) rather than the window (960), so the left inset reserves the
/// sidebar. Title ink 25 from the top edge, a 30px pill, then 68px source rows
/// with the one-line hint right under the last one.
Future<void> showSearchSourcesSheet(BuildContext context) {
  final search = LcbSearchScope.of(context);
  final store = StoreScope.of(context);
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    // 直播源没有站点、也不走关键词搜索，放进这个「勾选参与搜索」的列表只会
    // 给用户一个无效选项；store 里已有统一的可搜索源判定，这里只读结果。
    builder: (_) => _SearchSourcesDialog(
      search: search,
      sources: store.searchableSources,
    ),
  );
}

class _SearchSourcesDialog extends StatelessWidget {
  const _SearchSourcesDialog({required this.search, required this.sources});

  final LcbSearch search;
  final List<SourceInfo> sources;

  @override
  Widget build(BuildContext context) {
    final compact = shellUsesBottomNav(MediaQuery.sizeOf(context).width);
    final allIds = sources.map((s) => s.id).toList(growable: false);
    return Dialog(
      backgroundColor: LcbColors.dialogSurface,
      // Centring happens inside the inset box, so reserving the sidebar on the
      // left pushes the sheet over the content column. On a phone there is no
      // sidebar to reserve, and a fixed 558px sheet would overflow a 411dp one.
      insetPadding: compact
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 24)
          : const EdgeInsets.only(
              left: LcbMetrics.sidebarWidth,
              top: 24,
              bottom: 24,
            ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(LcbRadius.sheet)),
      child: SizedBox(
        key: const ValueKey('search-sources-sheet'),
        width: compact ? double.maxFinite : 558,
        height: 561,
        child: Padding(
          // 1.1.9: pill 与资源行都距卡片 16px；标题另加 6 => 22px。
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: _TitleBar(onClose: () => Navigator.of(context).pop()),
              ),
              const SizedBox(height: 17),
              // LcbSearchScope is a ChangeNotifier, but this sheet is pushed
              // through the root navigator, so its context is not below the
              // scope and InheritedNotifier cannot rebuild it. Subscribe
              // explicitly: toggleSource/clearSources call notifyListeners,
              // and without this the tick marks never change on screen.
              Expanded(
                child: ListenableBuilder(
                  listenable: search,
                  builder: (context, _) => ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      if (sources.isEmpty)
                        const _NoSearchableSources()
                      else ...[
                        _ClearAllPill(
                          allSelected: search.allSourcesSelected(allIds),
                          onClear: () => search.clearSources(allIds),
                          onSelectAll: search.selectAllSources,
                        ),
                        const SizedBox(height: 20),
                        for (final source in sources) ...[
                          _SourceRow(
                            source: source,
                            selected: search.isSourceSelected(source.id),
                            onTap: () => search.toggleSource(source.id, allIds),
                          ),
                          const SizedBox(height: 10),
                        ],
                        const SizedBox(height: 2),
                        Text(
                          '点资源加入或取消，可同时选多个，也可以整组全选；网络挂载只能单独搜索。',
                          style: TextStyle(
                            fontSize: LcbType.body,
                            height: 1.4,
                            color: LcbColors.settingsQuiet,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Only IPTV lists are configured: there is nothing a keyword search could hit,
/// so say so instead of showing an empty pill and a list with no rows.
class _NoSearchableSources extends StatelessWidget {
  const _NoSearchableSources();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 150),
        Icon(CupertinoIcons.tray_2, size: 32, color: LcbColors.settingsQuiet),
        const SizedBox(height: 14),
        Text(
          '还没有可搜索的影视资源',
          style: TextStyle(
            fontSize: LcbType.subtitle,
            fontWeight: FontWeight.w600,
            color: LcbColors.text,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '直播频道不支持按片名搜索，请先添加影视资源。',
          style: TextStyle(fontSize: LcbType.body, color: LcbColors.settingsQuiet),
        ),
      ],
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          '搜索哪些资源',
          style: TextStyle(
            fontSize: LcbType.section,
            fontWeight: FontWeight.w600,
            height: 1.0,
            color: LcbColors.text,
          ),
        ),
        const Spacer(),
        _CircleButton(icon: CupertinoIcons.xmark, onTap: onClose),
      ],
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: RemoteGestureDetector(
        onTap: onTap,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: LcbColors.card,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 12, color: LcbColors.text),
        ),
      ),
    );
  }
}

/// Mutually exclusive pill: 取消全部 while every source is ticked, 选择全部
/// once any of them is off. The minus/checkmark icon flips with it.
class _ClearAllPill extends StatelessWidget {
  const _ClearAllPill({
    required this.allSelected,
    required this.onClear,
    required this.onSelectAll,
  });

  final bool allSelected;
  final VoidCallback onClear;
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: RemoteGestureDetector(
        onTap: allSelected ? onClear : onSelectAll,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: LcbColors.card,
            borderRadius: LcbRadius.pill(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                allSelected
                    ? CupertinoIcons.minus_circle
                    : CupertinoIcons.check_mark_circled,
                size: 15,
                color: LcbColors.primaryDim,
              ),
              const SizedBox(width: 7),
              Text(
                allSelected ? '取消全部' : '选择全部',
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  fontWeight: FontWeight.w600,
                  height: 1.0,
                  color: LcbColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `TVBox · 59 个站点`, or just the English type label when nothing was parsed.
String _subtitleFor(SourceInfo source) {
  final kind = sourceTypeLabelOf(source.type);
  final sites = source.searchableSites.length;
  return sites == 0 ? kind : '$kind · $sites 个站点';
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final SourceInfo source;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: RemoteGestureDetector(
        onTap: onTap,
        child: Container(
          key: const ValueKey('search-source-row'),
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: LcbColors.card,
            borderRadius: BorderRadius.circular(LcbRadius.panel),
          ),
          child: Row(
            children: [
              Container(
                key: const ValueKey('search-source-icon'),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: LcbColors.dialogField,
                  borderRadius: BorderRadius.circular(LcbRadius.control),
                ),
                child: Icon(
                  switch (source.type) {
                    'tvbox' => CupertinoIcons.film,
                    'cat' => CupertinoIcons.square_grid_2x2,
                    _ => CupertinoIcons.tray_2,
                  },
                  size: 17,
                  color: LcbColors.text,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.subtitle,
                        fontWeight: FontWeight.w600,
                        height: 1.0,
                        color: LcbColors.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      // Naming the site count tells the user what ticking this
                      // source actually widens the search to.
                      _subtitleFor(source),
                      style: TextStyle(
                        fontSize: LcbType.body,
                        height: 1.0,
                        color: LcbColors.settingsQuiet,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (selected)
                Icon(
                  CupertinoIcons.checkmark_alt,
                  size: 18,
                  color: LcbColors.primaryDim,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
