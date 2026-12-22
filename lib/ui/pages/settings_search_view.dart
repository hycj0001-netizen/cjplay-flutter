import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../widgets/remote_focusable.dart';
import '../widgets/search_field.dart';

/// One searchable setting row, lifted from the real settings row builders so
/// the index can never drift from what the settings page actually shows.
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.title,
    required this.subtitle,
    required this.path,
    required this.subPage,
    this.fromRoot = false,
  });

  final String title;
  final String? subtitle;

  /// Original-style breadcrumb, e.g. 设置 › 数据与存储 › 数据.
  final String path;

  /// Sub-page id to open when the result is tapped. Empty means the settings
  /// root itself.
  final String subPage;

  /// True when the entry came from the settings root list (its title is the
  /// sub-page name, so there is no same-named row to scroll to after opening).
  final bool fromRoot;

  bool matches(String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    return title.toLowerCase().contains(q) ||
        (subtitle?.toLowerCase().contains(q) ?? false) ||
        path.toLowerCase().contains(q);
  }
}

/// 1.1.9 搜索设置 view. It opens INSIDE the settings content area —
/// the sidebar / bottom navigation stays fixed — and the shell header shows
/// the ← 搜索设置 title. No Scaffold, no AppBar, no Navigator route.
class SettingsSearchView extends StatefulWidget {
  const SettingsSearchView({
    super.key,
    required this.entries,
    required this.onPick,
  });

  final List<SettingsSearchEntry> entries;
  final void Function(SettingsSearchEntry entry) onPick;

  @override
  State<SettingsSearchView> createState() => _SettingsSearchViewState();
}

class _SettingsSearchViewState extends State<SettingsSearchView> {
  String _query = '';

  List<SettingsSearchEntry> get _results =>
      widget.entries.where((e) => e.matches(_query.trim())).toList();

  @override
  Widget build(BuildContext context) {
    final hasQuery = _query.trim().isNotEmpty;
    final results = hasQuery ? _results : const <SettingsSearchEntry>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1.1.9 实测：顶距 4、高 49、圆角 14（与设置卡同档），占位 16 号。
        LcbSearchField(
          fieldKey: const ValueKey('settings-search-field'),
          clearKey: const ValueKey('settings-search-clear'),
          query: _query,
          onChanged: (v) => setState(() => _query = v),
          hintText: '搜索设置项',
          autofocus: true,
        ),
        if (!hasQuery)
          // 1.1.9 空查询只给一段居中提示，不列全部设置项。
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 36),
              child: Align(
                alignment: Alignment.topCenter,
                child: Text(
                  '可以搜索所有设置项，包括各个子页面和弹窗里的选项，点一下直接跳过去。',
                  key: const ValueKey('settings-search-hint'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: LcbType.bodyLarge,
                    color: LcbColors.settingsQuiet,
                  ),
                ),
              ),
            ),
          )
        else ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(
              '${results.length} 个结果',
              key: const ValueKey('settings-search-count'),
              style: TextStyle(
                fontSize: LcbType.caption,
                color: LcbColors.settingsQuiet,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(LcbRadius.panel),
                  child: ColoredBox(
                    color: LcbColors.card,
                    child: Column(
                      children: [
                        for (var i = 0; i < results.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 66,
                              endIndent: 16,
                              color: LcbColors.cardDivider,
                            ),
                          _SettingsSearchResult(
                            entry: results[i],
                            onPick: widget.onPick,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SettingsSearchResult extends StatelessWidget {
  const _SettingsSearchResult({required this.entry, required this.onPick});

  final SettingsSearchEntry entry;
  final void Function(SettingsSearchEntry entry) onPick;

  @override
  Widget build(BuildContext context) {
    return ClickGestureDetector(
      key: ValueKey('settings-search-result-${entry.title}'),
      onTap: () => onPick(entry),
      child: ColoredBox(
        color: LcbColors.card,
        child: SizedBox(
          height: LcbMetrics.settingsRowHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: LcbColors.primaryDim,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.gear,
                    size: 18,
                    color: Color(0xFFFFFFFF),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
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
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        entry.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: LcbType.caption,
                          color: LcbColors.settingsQuiet,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 16,
                  color: LcbColors.sidebarLabel,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
