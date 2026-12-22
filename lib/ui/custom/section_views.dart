import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/detail_nav.dart';
import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/widgets/widget_center.dart';
import '../../services/widgets/widget_models.dart';
import '../widgets/hero_banner.dart';
import '../widgets/media_card.dart';
import '../widgets/rail.dart';
import 'widget_search_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import '../widgets/remote_focusable.dart';

/// 一个组件区域按选中的展示方式画出来，对应原版 `section_views.dart`。
/// 「视图调整」的四个开关在这里真正生效：标题显隐、排序切换、年份、卡片大小。
class SectionViewWidget extends StatefulWidget {
  const SectionViewWidget({
    super.key,
    required this.section,
    required this.items,
    required this.onRetry,
  });

  final PageSection section;
  final List<MediaItem> items;
  final VoidCallback onRetry;

  @override
  State<SectionViewWidget> createState() => _SectionViewWidgetState();
}

class _SectionViewWidgetState extends State<SectionViewWidget> {
  bool _descending = false;

  PageSection get _section => widget.section;

  /// 「显示排序」开着时点标题栏的排序按钮，真正把这一区的内容倒过来。
  List<MediaItem> get _items {
    final source = widget.items;
    return _descending ? source.reversed.toList(growable: false) : source;
  }

  @override
  Widget build(BuildContext context) {
    final title = _section.title.trim().isEmpty
        ? _section.categoryName
        : _section.title.trim();
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_section.showTitle)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LcbMetrics.pagePadding,
            ),
            child: Row(
              children: [
                Expanded(
                  child: SectionHeader(
                    title: title.isEmpty ? '组件区域' : title,
                  ),
                ),
                if (_section.showSort)
                  IconButton(
                    onPressed: () => setState(() => _descending = !_descending),
                    icon: Icon(
                      _descending
                          ? CupertinoIcons.sort_down
                          : CupertinoIcons.sort_up,
                      size: 16,
                    ),
                    color: LcbColors.textSecondary,
                    tooltip: _descending ? '点击改为正序' : '点击改为倒序',
                    splashRadius: 18,
                  ),
                if (_section.source == SectionSource.widget)
                  IconButton(
                    onPressed: () => _search(context),
                    icon: const Icon(CupertinoIcons.search, size: 16),
                    color: LcbColors.textSecondary,
                    tooltip: '搜索组件内容',
                    splashRadius: 18,
                  ),
              ],
            ),
          ),
        if (_section.showTitle) const SizedBox(height: 12),
        if (items.isEmpty)
          Padding(
padding: const EdgeInsets.symmetric(
              horizontal: LcbMetrics.pagePadding,
              vertical: 18,
            ),
            child: Text(
              '这个区域还没有内容',
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                color: LcbColors.textSecondary,
              ),
            ),
          )
        else
          switch (_section.view) {
            SectionView.hero => HeroBanner(items: items.take(8).toList()),
            SectionView.grid => _grid(context, items),
            SectionView.list => _list(context, items),
            SectionView.rail => _rail(context, items),
          },
      ],
    );
  }

  Future<void> _search(BuildContext context) async {
    final store = StoreScope.of(context);
    final widget = WidgetCenter.widget(store, _section.widgetId);
    if (widget == null) return;
    WidgetModule? module;
    for (final candidate in widget.modules) {
      if (candidate.id == _section.moduleId) module = candidate;
    }
    module ??= widget.modules.firstOrNull;
    if (module == null) return;
    await showRemoteDialog<void>(
      context: context,
      builder: (_) => WidgetSearchDialog(
        section: _section,
        widget: widget,
        module: module!,
      ),
    );
  }

  Widget _rail(BuildContext context, List<MediaItem> items) {
    final width = HomePosterWidth.of(context) * _section.cardSize.scale;
    return LcbRail(
      height: width * 1.5 + 30,
      artHeight: width * 1.5,
      cardWidth: width,
      itemCount: items.length,
      itemBuilder: (_, i) => PosterCard(
        item: items[i],
        width: width,
        showYear: _section.showYear,
        onTap: () => LcbDetailScope.openOf(context, items[i]),
      ),
    );
  }

  Widget _grid(BuildContext context, List<MediaItem> items) {
    // 卡片大小通过列数反向体现：大卡片列更少、单张更宽。
    final crossAxisCount = switch (_section.cardSize) {
      CardSize.small => 6,
      CardSize.medium => 5,
      CardSize.large => 4,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: LcbMetrics.pagePadding),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          mainAxisSpacing: 18,
          crossAxisSpacing: LcbMetrics.posterGap,
          childAspectRatio: 2 / 3,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => PosterCard(
          item: items[i],
          width: 180 * _section.cardSize.scale,
          showYear: _section.showYear,
          onTap: () => LcbDetailScope.openOf(context, items[i]),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<MediaItem> items) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: LcbMetrics.pagePadding),
      child: Column(
        children: [
          for (final item in items)
            ClickGestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => LcbDetailScope.openOf(context, item),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(LcbRadius.sm),
                      child: SizedBox(
                        width: 56,
                        height: 78,
                        child: item.image == null || item.image!.isEmpty
                            ? Icon(
                                CupertinoIcons.photo,
                                color: LcbColors.textTertiary,
                              )
                            : Image.network(
                                item.image!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Icon(
                                  CupertinoIcons.photo,
                                  color: LcbColors.textTertiary,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              style: TextStyle(
                                fontSize: LcbType.subtitle,
                                fontWeight: FontWeight.w600,
                                color: LcbColors.text,
                              ),
                              children: [
                                TextSpan(text: item.title),
                                if (_section.showYear && item.year != null)
                                  TextSpan(
                                    text: ' · ${item.year}',
                                    style: TextStyle(
                                      fontSize: LcbType.caption,
                                      fontWeight: FontWeight.w400,
                                      color: LcbColors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (item.subtitle != null && item.subtitle!.isNotEmpty)
                            Text(
                              item.subtitle!,
                              style: TextStyle(
                                fontSize: LcbType.caption,
                                color: LcbColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 和首页同一条收缩规则：卡片随内容宽度变化，不把海报放大到失真。
class HomePosterWidth {
  static double of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final content = width - LcbMetrics.pagePadding * 2 - 220;
    return HomePagePosterWidth.value(content);
  }
}

/// 单独抽出来，避免 section_views 反向 import home_page。
class HomePagePosterWidth {
  static double value(double contentWidth) =>
      contentWidth < 480 ? 130 : (contentWidth / 7.25).clamp(130.0, 196.0);
}
