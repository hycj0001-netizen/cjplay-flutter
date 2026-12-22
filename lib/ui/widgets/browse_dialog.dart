import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../services/spider_client.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

/// What the browse panel was asked to show: one category plus any narrowing
/// conditions, ready for `GridPage`.
class BrowseChoice {
  const BrowseChoice({
    required this.title,
    required this.typeId,
    this.filters = const {},
  });

  /// The category's display name, e.g. 电影.
  final String title;

  final String typeId;

  /// Only the picks that narrow the list (`class` / `area` / `year` / `by`),
  /// with empty values dropped.
  final Map<String, String> filters;
}

/// A source's own options, with a 全部 in front when it did not ship one
/// (the `by` group lists only 时间/人气/评分).
List<SpiderFilterOption> _optionsOf(SpiderFilterGroup group) {
  if (group.options.any((o) => o.value.isEmpty)) return group.options;
  return [
    const SpiderFilterOption(label: '全部', value: ''),
    ...group.options,
  ];
}

/// 1.1.9 moved the browse panel out of its dialog and onto the home page: the
/// header's ⊞ toggles a plain-text category row just under the header, and
/// picking a category shows that grid inline instead of pushing a new page.
///
/// Only the presentation moved -- the data is still the site's own `home`
/// answer, and the choice handed back is the same [BrowseChoice] the grid
/// consumes. No fixtures: a source that does not answer says so here.
class HomeBrowseBar extends StatefulWidget {
  const HomeBrowseBar({
    super.key,
    this.load,
    this.selection,
    required this.onPick,
  });

  final Future<SpiderHome?> Function()? load;

  /// The category currently shown inline, so the chosen pill stays marked.
  final BrowseChoice? selection;

  final ValueChanged<BrowseChoice> onPick;

  @override
  State<HomeBrowseBar> createState() => _HomeBrowseBarState();
}

class _HomeBrowseBarState extends State<HomeBrowseBar> {
  SpiderHome? _home;
  String? _error;
  bool _loading = true;
  String _tid = '';
  final Map<String, String> _picked = {};

  /// Same seam as GridPage: the store is an inherited widget, so it can only
  /// be read after initState. Looking it up in initState throws
  /// dependOnInheritedWidgetOfExactType before initState completed.
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final loader = widget.load ?? StoreScope.of(context).browseHome;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final home = await loader();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _home = home;
      if (home == null) {
        _error = '这个平台没有答上来';
        return;
      }
      if (home.classes.isEmpty) {
        _error = '当前平台没有可浏览的分类';
        return;
      }
      // 1.1.9 opens with no category picked: the row is just 分类: 电影 电视剧…
      // with nothing tinted. Only restore a highlight when a choice was
      // already made, otherwise the first category would look pre-selected.
      _tid = widget.selection?.typeId ?? '';
    });
  }

  List<SpiderFilterGroup> get _groups =>
      _home?.groupsFor(_tid) ?? const <SpiderFilterGroup>[];

  String get _title {
    for (final c in _home?.classes ?? const <SpiderClass>[]) {
      if (c.typeId == _tid) return c.name;
    }
    return '';
  }

  void _emit() {
    widget.onPick(
      BrowseChoice(
        title: _title,
        typeId: _tid,
        filters: Map<String, String>.unmodifiable(_picked),
      ),
    );
  }

  void _pickCategory(String tid) {
    if (tid == _tid) return;
    setState(() {
      _tid = tid;
      // Ids behind 电影/喜剧 mean nothing under 剧集: drop the old picks.
      _picked.clear();
    });
    _emit();
  }

  void _pickFilter(SpiderFilterGroup group, String value) {
    setState(() {
      if (value.isEmpty) {
        _picked.remove(group.key);
      } else {
        _picked[group.key] = value;
      }
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return SizedBox(
        height: 38,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: LcbColors.primaryDim,
            ),
          ),
        ),
      );
    }
    if (_error != null) {
      // Same compact card as the home page's stale-rails note: a bare grey
      // sentence here read like a rendering bug instead of a failed request.
      // A load failure can be retried; a source that answered with no classes
      // cannot, so only the former gets the button.
      final gutter = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 8),
        child: Container(
          key: const ValueKey('home-browse-error'),
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          decoration: BoxDecoration(
            color: LcbColors.card,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.exclamationmark_circle,
                size: 15,
                color: LcbColors.textTertiary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _error!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: LcbType.body,
                    color: LcbColors.textSecondary,
                  ),
                ),
              ),
              if (_home == null)
                TextButton(
                  key: const ValueKey('home-browse-retry'),
                  onPressed: _load,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '重试',
                    style: TextStyle(fontSize: LcbType.body),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    // Same gutter as the home rails: 1.1.9 inks 分类: at x=272 screen, which is
    // the 224px sidebar plus the 40px content gutter (plus the rail's 8px card
    // inset). Without it the row hugs the sidebar and reads misaligned.
    // 1.1.9 inks 分类: at y=87 with the header ending at y=50 -- a 37px gap.
    // Our row was 18px too high against the header, so keep a 20px top inset.
    final gutter = LcbMetrics.pagePaddingFor(MediaQuery.sizeOf(context).width);
    return Padding(
      padding: EdgeInsets.only(
        left: gutter,
        right: gutter,
        top: 20,
        bottom: 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 18,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '分类:',
key: const ValueKey('home-browse-label'),
                style: TextStyle(
                  fontSize: LcbType.body,
                  color: LcbColors.settingsQuiet,
                ),
              ),
              for (final c in _home!.classes)
                _TextChoice(
                  label: c.name,
                  selected: c.typeId == _tid,
                  onTap: () => _pickCategory(c.typeId),
                ),
            ],
          ),
          for (final group in _groups) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 18,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final option in _optionsOf(group))
                  _TextChoice(
                    label: option.label,
                    selected: (_picked[group.key] ?? '') == option.value,
                    onTap: () => _pickFilter(group, option.value),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Plain text, not a pill: 1.1.9's inline row inks the chosen category in the
/// theme tint (#9186C2) and leaves the others grey (#6E6E73) on white.
class _TextChoice extends StatelessWidget {
  const _TextChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RemoteGestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          label,
          key: ValueKey('home-browse-choice-$label'),
          style: TextStyle(
            fontSize: LcbType.body,
            color: selected ? LcbColors.primaryDim : LcbColors.settingsQuiet,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}



