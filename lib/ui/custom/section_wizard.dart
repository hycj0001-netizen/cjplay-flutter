/// 1.1.9 里这是三个**各自独立**的底部弹框，不是一个向导里的三页：
///   点 + → 选择视图 → 选择数据源 → 配置视图。
/// 三个函数分别弹窗，前一个确认后才弹下一个；取消任一个就整条流程作废。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/spider_client.dart';
import '../../services/widgets/widget_center.dart';
import '../../services/widgets/widget_models.dart';
import '../widgets/remote_dialog_scope.dart';
import '../widgets/remote_focusable.dart';

/// 视图文案按 1.1.9「选择视图」弹框对齐；slug 保持旧值不动，存量设置照常读。
const Map<SectionView, String> kSectionViewHints = {
  SectionView.rail: '16:9 横版封面卡片',
  SectionView.grid: '2:3 竖版海报卡片',
  SectionView.list: '左侧海报 + 右侧信息',
  SectionView.hero: '首页顶部的大图轮播',
};

/// 第一步：选择视图。选中一张卡即确认并返回。
Future<SectionView?> showViewPicker(
  BuildContext context, {
  SectionView? initial,
}) => showRemoteDialog<SectionView>(
  context: context,
  barrierColor: const Color(0x78000000),
  builder: (_) => _BottomSheet(
    title: '选择视图',
    leading: '取消',
    onLeading: () => Navigator.of(context).pop(),
    child: _ViewPicker(initial: initial ?? SectionView.rail),
  ),
);

class _ViewPicker extends StatefulWidget {
  const _ViewPicker({required this.initial});

  final SectionView initial;

  @override
  State<_ViewPicker> createState() => _ViewPickerState();
}

class _ViewPickerState extends State<_ViewPicker> {
  late final SectionView _selected = widget.initial;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
    children: [
      for (final view in SectionView.values) ...[
        if (view != SectionView.values.first) const SizedBox(height: 14),
        _ViewChoice(
          view: view,
          hint: kSectionViewHints[view] ?? '',
          selected: _selected == view,
          onTap: () => Navigator.of(context).pop(view),
        ),
      ],
    ],
  );
}

/// 第二步：选择数据源。返回用户选中的真实来源，取消返回 null。
class SectionSourceChoice {
  const SectionSourceChoice({
    required this.source,
    required this.label,
    this.widgetId = '',
    this.moduleId = '',
    this.categoryId = '',
    this.categoryName = '',
  });

  final SectionSource source;
  final String label;
  final String widgetId;
  final String moduleId;
  final String categoryId;
  final String categoryName;
}

Future<SectionSourceChoice?> showDataSourcePicker(
  BuildContext context, {
  required List<SpiderClass> categories,
}) {
  final store = StoreScope.of(context);
  // 1.1.9 资源卡片两行是「源名 / 源分组」，不是首页站点的名称和类型编号。
  // 分组名留空时按类型自动分组，和资源页 common_pages 的规则保持一致。
  final source = store.currentSource;
  final sourceName = source?.name ?? '';
  final sourceGroup = source == null
      ? ''
      : source.groupName.isNotEmpty
      ? source.groupName
      : sourceTypeLabelOf(source.type);
  return showRemoteDialog<SectionSourceChoice>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _DataSourcePicker(
      categories: categories,
      widgets: WidgetCenter.widgets(store),
      sourceName: sourceName,
      sourceGroup: sourceGroup,
    ),
  );
}

class _Child {
  const _Child({required this.id, required this.title});

  final String id;
  final String title;
}

class _Entry {
  const _Entry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.children = const [],
    required this.source,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final List<_Child> children;
  final SectionSource source;
}

class _Group {
  const _Group(this.label, this.entries);

  final String label;
  final List<_Entry> entries;
}

/// 内置组件是随应用分发的真实数据源；本机仓库未恢复时给出明确提示，
/// 而不是把原版截图里的三行做成点了没反应的假卡片。
List<_Group> _buildGroups({
  required List<SpiderClass> categories,
  required List<WidgetInfo> widgets,
  required String sourceName,
  required String sourceGroup,
}) {
  final builtins =
      <
        ({String id, String title, String subtitle, IconData icon, Color color})
      >[
        (
          id: 'builtin.bangumi',
          title: 'Bangumi 番组计划',
          subtitle: '每日放送、季度新番、排行榜与标签索引',
          icon: CupertinoIcons.cube_fill,
          color: LcbColors.sysPurple,
        ),
        (
          id: 'builtin.mikan',
          title: '蜜柑计划',
          subtitle: '每日放送、最近更新、季度新番，各字幕组磁力直接播放',
          icon: CupertinoIcons.cube_fill,
          color: LcbColors.sysPurple,
        ),
        (
          id: 'builtin.tmdb',
          title: 'TMDB',
          subtitle: '趋势、热门、上映与高分',
          icon: CupertinoIcons.film_fill,
          color: LcbColors.sysBlue,
        ),
      ];

  final componentEntries = <_Entry>[];
  final tmdbEntries = <_Entry>[];
  final missing = <String>[];
  for (final builtin in builtins) {
    final widget = widgets
        .where((item) => item.id == builtin.id)
        .cast<WidgetInfo?>()
        .firstOrNull;
    if (widget == null) {
      missing.add(builtin.id);
      continue;
    }
    final entry = _Entry(
      id: builtin.id,
      title: builtin.title,
      subtitle: builtin.subtitle,
      icon: builtin.icon,
      color: builtin.color,
      children: [
        for (final module in widget.modules)
          _Child(id: module.id, title: module.title),
      ],
      source: SectionSource.widget,
    );
    if (builtin.id == 'builtin.tmdb') {
      tmdbEntries.add(entry);
    } else {
      componentEntries.add(entry);
    }
  }

  return [
    if (componentEntries.isNotEmpty) _Group('', componentEntries),
    if (tmdbEntries.isNotEmpty) _Group('TMDB', tmdbEntries),
    if (categories.isNotEmpty)
      _Group('资源', [
        _Entry(
          id: 'resource',
          title: sourceName.isNotEmpty ? sourceName : '当前资源',
          subtitle: sourceGroup.isNotEmpty ? sourceGroup : '资源',
          icon: CupertinoIcons.rectangle_on_rectangle,
          color: LcbColors.sysGray,
          children: [
            for (final category in categories)
              _Child(id: category.typeId, title: category.name),
          ],
          source: SectionSource.category,
        ),
      ]),
    if (missing.isNotEmpty)
      _Group('未安装的内置组件', [
        for (final id in missing)
          _Entry(
            id: id,
            title: switch (id) {
              'builtin.bangumi' => 'Bangumi 番组计划',
              'builtin.mikan' => '蜜柑计划',
              _ => 'TMDB',
            },
            subtitle: '设置 → 组件 → 恢复内置组件库后可选',
            icon: CupertinoIcons.cube_fill,
            color: LcbColors.sysGray,
            source: SectionSource.widget,
          ),
      ]),
  ];
}

class _DataSourcePicker extends StatefulWidget {
  const _DataSourcePicker({
    required this.categories,
    required this.widgets,
    required this.sourceName,
    required this.sourceGroup,
  });

  final List<SpiderClass> categories;
  final List<WidgetInfo> widgets;
  final String sourceName;
  final String sourceGroup;

  @override
  State<_DataSourcePicker> createState() => _DataSourcePickerState();
}

class _DataSourcePickerState extends State<_DataSourcePicker> {
  String? _expanded;
  _Entry? _chosenEntry;
  _Child? _chosenChild;

  bool get _hasChoice =>
      _chosenEntry != null &&
      (_chosenEntry!.children.isEmpty || _chosenChild != null);

  SectionSourceChoice _result() {
    final entry = _chosenEntry!;
    return SectionSourceChoice(
      source: entry.source,
      label: _chosenChild?.title ?? entry.title,
      widgetId: entry.source == SectionSource.widget ? entry.id : '',
      moduleId: entry.source == SectionSource.widget
          ? (_chosenChild?.id ?? '')
          : '',
      categoryId: entry.source == SectionSource.category
          ? (_chosenChild?.id ?? '')
          : '',
      categoryName: entry.source == SectionSource.category
          ? (_chosenChild?.title ?? '')
          : '',
    );
  }

  void _pick(_Entry entry, _Child child) {
    if (entry.subtitle.contains('恢复内置组件库')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请先到 设置 → 组件 恢复内置组件库'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() {
      _chosenEntry = entry;
      _chosenChild = child;
      if (entry.children.isEmpty) _expanded = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final groups = _buildGroups(
      categories: widget.categories,
      widgets: widget.widgets,
      sourceName: widget.sourceName,
      sourceGroup: widget.sourceGroup,
    );
    return _BottomSheet(
      title: '选择数据源',
      leading: '取消',
      onLeading: () => Navigator.of(context).pop(),
      trailing: '下一步',
      trailingEnabled: _hasChoice,
      onTrailing: () => Navigator.of(context).pop(_result()),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (groups.isEmpty)
            Padding(
padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  '还没有可用的数据源，先在当前资源里加一个站点或导入组件仓库。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: LcbType.bodyLarge,
                    color: LcbColors.textSecondary,
                  ),
                ),
              ),
            ),
          for (final group in groups) ...[
            if (group.label.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
                child: Text(
                  group.label,
                  style: TextStyle(
                    fontSize: LcbType.body,
                    color: LcbColors.textSecondary,
                  ),
                ),
              ),
            for (final entry in group.entries) ...[
              _SourceCard(
                entry: entry,
                expanded: _expanded == entry.id,
                chosen:
                    _chosenEntry?.id == entry.id &&
                    (entry.children.isEmpty || _chosenChild != null),
                chosenChildId: _chosenChild?.id,
                onTap: () => setState(
                  () => _expanded = _expanded == entry.id ? null : entry.id,
                ),
                onChildTap: (child) => _pick(entry, child),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

/// 第三步：配置视图。预览/数据源两行照原版，标题在此填，保存成区域。
Future<PageSection?> showViewConfig(
  BuildContext context, {
  required SectionSourceChoice choice,
  required SectionView view,
  PageSection? initial,
  bool heroOnly = false,
}) => showRemoteDialog<PageSection>(
  context: context,
  barrierColor: const Color(0x78000000),
  builder: (_) => _ViewConfig(
    choice: choice,
    view: heroOnly ? SectionView.hero : view,
    initial: initial,
    heroOnly: heroOnly,
  ),
);

class _ViewConfig extends StatefulWidget {
  const _ViewConfig({
    required this.choice,
    required this.view,
    this.initial,
    this.heroOnly = false,
  });

  final SectionSourceChoice choice;
  final SectionView view;
  final PageSection? initial;
  final bool heroOnly;

  @override
  State<_ViewConfig> createState() => _ViewConfigState();
}

class _ViewConfigState extends State<_ViewConfig> {
  late final TextEditingController _title = TextEditingController(
    text: widget.initial?.title ?? '',
  );
  late SectionView _view = widget.view;
  late bool _showSort = widget.initial?.showSort ?? false;
  late bool _showTitle = widget.initial?.showTitle ?? true;
  late bool _showYear = widget.initial?.showYear ?? true;
  late CardSize _cardSize = widget.initial?.cardSize ?? CardSize.small;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// 1.1.9「视图调整 → 视图」：再弹一次选择视图框，选完就地更新，
  /// 不是摆着不能点的状态文字。
  Future<void> _pickView() async {
    final picked = await showViewPicker(context, initial: _view);
    if (picked == null || !mounted) return;
    setState(() => _view = picked);
  }

  PageSection _result() => PageSection(
    id: widget.initial?.id ?? newSectionId(),
    title: widget.heroOnly ? '轮播图' : _title.text.trim(),
    view: widget.heroOnly ? SectionView.hero : _view,
    source: widget.choice.source,
    widgetId: widget.choice.widgetId,
    moduleId: widget.choice.moduleId,
    categoryId: widget.choice.categoryId,
    categoryName: widget.choice.categoryName,
    showSort: _showSort,
    showTitle: _showTitle,
    showYear: _showYear,
    cardSize: _cardSize,
  );

  @override
  Widget build(BuildContext context) => _BottomSheet(
    title: '配置视图',
    leading: '返回',
    onLeading: () => Navigator.of(context).pop(),
    trailing: '保存',
    trailingEnabled: true,
    onTrailing: () => Navigator.of(context).pop(_result()),
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [
        const _ConfigLabel('预览'),
        Padding(
padding: const EdgeInsets.fromLTRB(2, 8, 2, 20),
          child: Text(
            '没有内容',
            style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.textSecondary),
          ),
        ),
        const _ConfigLabel('组件标题'),
        const SizedBox(height: 8),
        TextField(
          controller: _title,
          decoration: InputDecoration(
            hintText: '可留空，默认用数据源名称',
            filled: true,
            fillColor: LcbColors.dialogGroup,
            isDense: true,
            border: const OutlineInputBorder(
              borderSide: BorderSide.none,
              borderRadius: BorderRadius.all(Radius.circular(LcbRadius.control)),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            suffixIcon: _title.text.isEmpty
                ? null
                : ClickGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _title.clear()),
                    child: Padding(
padding: const EdgeInsets.all(12),
                      child: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: 16,
                        color: LcbColors.settingsQuiet,
                      ),
                    ),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        // 轮播图的展示方式固定，原版不给「视图调整」这一组。
        if (!widget.heroOnly) ...[
          const SizedBox(height: 20),
          const _ConfigLabel('视图调整'),
          const SizedBox(height: 8),
          _ViewAdjustCard(
            view: _view,
            onViewTap: _pickView,
            showSort: _showSort,
            onSort: (v) => setState(() => _showSort = v),
            showTitle: _showTitle,
            onTitle: (v) => setState(() => _showTitle = v),
            showYear: _showYear,
            onYear: (v) => setState(() => _showYear = v),
            cardSize: _cardSize,
            onCardSize: (v) => setState(() => _cardSize = v),
          ),
        ],
        const SizedBox(height: 20),
        const _ConfigLabel('数据源'),
        const SizedBox(height: 8),
        _ConfigRow(label: widget.choice.label, onTap: () {}),
      ],
    ),
  );
}

/// 原版「视图调整」灰底卡片：视图 / 显示排序 / 显示标题 / 显示年份 / 卡片大小。
class _ViewAdjustCard extends StatelessWidget {
  const _ViewAdjustCard({
    required this.view,
    required this.onViewTap,
    required this.showSort,
    required this.onSort,
    required this.showTitle,
    required this.onTitle,
    required this.showYear,
    required this.onYear,
    required this.cardSize,
    required this.onCardSize,
  });

  final SectionView view;
  final VoidCallback onViewTap;
  final bool showSort;
  final ValueChanged<bool> onSort;
  final bool showTitle;
  final ValueChanged<bool> onTitle;
  final bool showYear;
  final ValueChanged<bool> onYear;
  final CardSize cardSize;
  final ValueChanged<CardSize> onCardSize;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: LcbColors.dialogGroup,
      borderRadius: BorderRadius.circular(LcbRadius.card),
    ),
    child: Column(
      children: [
        _adjustRow(
          child: ClickGestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onViewTap,
            child: Row(
              children: [
                const Text('视图', style: TextStyle(fontSize: LcbType.title)),
                const Spacer(),
                Text(
                  view.label,
                  style: TextStyle(
                    fontSize: LcbType.title,
                    color: LcbColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 15,
                  color: LcbColors.chevron,
                ),
              ],
            ),
          ),
        ),
        _adjustRow(
          child: Row(
            children: [
              const Text('显示排序', style: TextStyle(fontSize: LcbType.title)),
              const Spacer(),
              Switch(value: showSort, onChanged: onSort),
            ],
          ),
        ),
        _adjustRow(
          child: Row(
            children: [
              const Text('显示标题', style: TextStyle(fontSize: LcbType.title)),
              const Spacer(),
              Switch(value: showTitle, onChanged: onTitle),
            ],
          ),
        ),
        _adjustRow(
          child: Row(
            children: [
              const Text('显示年份', style: TextStyle(fontSize: LcbType.title)),
              const Spacer(),
              Switch(value: showYear, onChanged: onYear),
            ],
          ),
        ),
        _adjustRow(
          last: true,
          child: Row(
            children: [
              const Text('卡片大小', style: TextStyle(fontSize: LcbType.title)),
              const Spacer(),
              _CardSizeChoice(value: cardSize, onChanged: onCardSize),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _adjustRow({required Widget child, bool last = false}) => Column(
    children: [
      SizedBox(height: 52, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: child,
      )),
      if (!last) const Divider(height: 1, indent: 14, endIndent: 14),
    ],
  );
}

/// 卡片大小三选：小 / 中 / 大，选中的是紫色胶囊。
class _CardSizeChoice extends StatelessWidget {
  const _CardSizeChoice({required this.value, required this.onChanged});

  final CardSize value;
  final ValueChanged<CardSize> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: LcbColors.dialogSurface,
      borderRadius: BorderRadius.circular(LcbRadius.panel),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final size in CardSize.values)
          ClickGestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(size),
            child: Container(
              width: 34,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: value == size ? LcbColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(LcbRadius.control),
              ),
              child: Text(
                size.label,
                style: TextStyle(
                  fontSize: LcbType.caption,
                  color: value == size ? Colors.white : LcbColors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 1.1.9 三个弹框共用的底部抽屉外壳：顶边圆角、顶部拖拽条、左右动作。
class _BottomSheet extends StatelessWidget {
  const _BottomSheet({
    required this.title,
    required this.leading,
    required this.onLeading,
    required this.child,
    this.trailing,
    this.trailingEnabled = true,
    this.onTrailing,
  });

  final String title;
  final String leading;
  final VoidCallback onLeading;
  final Widget child;
  final String? trailing;
  final bool trailingEnabled;
  final VoidCallback? onTrailing;

  @override
  Widget build(BuildContext context) => Material(
    // showRemoteDialog 的对话框路由没有 Material 祖先；配置视图里的
    // TextField 必须有 Material 才能工作，这里补上透明的一层。
    color: Colors.transparent,
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        width: 620,
        height: 700,
        decoration: BoxDecoration(
          color: LcbColors.dialogSurface,
          // ignore: prefer_const_constructors
          borderRadius: BorderRadius.vertical(top: Radius.circular(LcbRadius.sheet)),
        ),
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: SizedBox(
                width: 36,
                height: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFD8D8DD),
                    borderRadius: BorderRadius.all(Radius.circular(LcbRadius.hairline)),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    // 原版顶栏的「取消 / 下一步」就是可点击的纯文字，没有按钮底。
                    SizedBox(
                      width: 64,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _SheetAction(
                          label: leading,
                          onTap: onLeading,
                          enabled: true,
                          enabledColor: LcbColors.textSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: LcbType.section,
                          fontWeight: FontWeight.w700,
                          color: LcbColors.text,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: trailing == null
                          ? const SizedBox()
                          : Align(
                              alignment: Alignment.centerRight,
                              child: _SheetAction(
                                label: trailing!,
                                onTap: onTrailing ?? () {},
                                enabled: trailingEnabled,
                                enabledColor: LcbColors.primary,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: LcbColors.dialogField),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

/// 底部抽屉顶栏的可点击文字：没有按钮底、没有按钮内边距，单行不换行。
class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.label,
    required this.onTap,
    required this.enabled,
    required this.enabledColor,
  });

  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final Color enabledColor;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: enabled ? onTap : null,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: TextStyle(
          fontSize: LcbType.title,
          color: enabled ? enabledColor : const Color(0xFFB9B9BE),
        ),
      ),
    ),
  );
}

/// 视图预览卡：用真实卡片形状画出横版/竖版/侧边/轮播的差异。
class _ViewChoice extends StatelessWidget {
  const _ViewChoice({
    required this.view,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final SectionView view;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: selected ? LcbColors.primaryContainer : Colors.white,
        borderRadius: BorderRadius.circular(LcbRadius.panel),
        border: Border.all(
          color: selected ? LcbColors.primary : const Color(0xFFECECF0),
          width: selected ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            view.label,
            style: TextStyle(
              fontSize: LcbType.subtitle,
              fontWeight: FontWeight.w700,
              color: LcbColors.text,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            hint,
            style: TextStyle(
              fontSize: LcbType.caption,
              color: LcbColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(height: 78, child: _ViewPreview(view: view)),
        ],
      ),
    ),
  );
}

/// 占位块也按视图比例画：竖向卡片是 2:3 竖条，侧边卡是左海报 + 右信息，
/// 轮播是大横图，横版卡片是 16:9 横条。即使没有内容，形状也要说得通。
class _ViewPreview extends StatelessWidget {
  const _ViewPreview({required this.view});

  final SectionView view;

  static const _block = Color(0xFFE4E2EA);

  @override
  Widget build(BuildContext context) => switch (view) {
    SectionView.grid => Row(
      children: [
        for (final i in [0, 1, 2]) ...[
          if (i > 0) const SizedBox(width: 12),
          Container(width: 46, height: 69, color: _block),
        ],
      ],
    ),
    SectionView.list => Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final i in [0, 1]) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              Container(width: 26, height: 35, color: _block),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      height: 11,
                      color: _block,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 140,
                      height: 7,
                      color: _block.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 96,
                      height: 7,
                      color: _block.withValues(alpha: 0.6),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
    SectionView.hero => Row(
      children: [
        Container(width: 190, height: 78, color: _block),
        const SizedBox(width: 10),
        Container(width: 60, height: 78, color: _block.withValues(alpha: 0.5)),
        const SizedBox(width: 8),
        Container(width: 60, height: 78, color: _block.withValues(alpha: 0.35)),
      ],
    ),
    SectionView.rail => Row(
      children: [
        for (final i in [0, 1, 2]) ...[
          if (i > 0) const SizedBox(width: 10),
          Container(width: 112, height: 63, color: _block),
        ],
      ],
    ),
  };
}

class _ConfigLabel extends StatelessWidget {
  const _ConfigLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: LcbType.body, color: LcbColors.textSecondary),
  );
}

class _ConfigRow extends StatelessWidget {
  const _ConfigRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    onTap: onTap,
    child: Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: LcbColors.dialogGroup,
        borderRadius: BorderRadius.circular(LcbRadius.card),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: LcbType.title, color: LcbColors.text),
          ),
          const Spacer(),
          Icon(
            CupertinoIcons.chevron_right,
            size: 15,
            color: LcbColors.chevron,
          ),
        ],
      ),
    ),
  );
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.entry,
    required this.expanded,
    required this.chosen,
    required this.chosenChildId,
    required this.onTap,
    required this.onChildTap,
  });

  final _Entry entry;
  final bool expanded;
  final bool chosen;
  final String? chosenChildId;
  final VoidCallback onTap;
  final ValueChanged<_Child> onChildTap;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: chosen ? LcbColors.primaryContainer : LcbColors.dialogGroup,
      borderRadius: BorderRadius.circular(LcbRadius.panel),
    ),
    child: Column(
      children: [
        SizedBox(
          height: 64,
          child: RemoteGestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: entry.children.isEmpty
                ? () => onChildTap(const _Child(id: '', title: ''))
                : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: entry.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(LcbRadius.control),
                    ),
                    child: Icon(entry.icon, size: 18, color: entry.color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          style: TextStyle(
                            fontSize: LcbType.title,
                            fontWeight: FontWeight.w600,
                            color: LcbColors.text,
                          ),
                        ),
                        if (entry.subtitle.isNotEmpty)
                          Text(
                            entry.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: LcbType.label,
                              color: LcbColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (entry.children.isNotEmpty)
                    Icon(
                      expanded
                          ? CupertinoIcons.chevron_up
                          : CupertinoIcons.chevron_down,
                      size: 15,
                      color: LcbColors.chevron,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (expanded) ...[
          const Divider(height: 1, indent: 14, endIndent: 14),
          for (final child in entry.children) ...[
            RemoteGestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChildTap(child),
              child: SizedBox(
                height: 44,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      const SizedBox(width: 46),
                      Expanded(
                        child: Text(
                          child.title,
                          style: TextStyle(
                            fontSize: LcbType.bodyLarge,
                            color: LcbColors.text,
                          ),
                        ),
                      ),
                      if (child.id == chosenChildId)
                        Icon(
                          CupertinoIcons.check_mark,
                          size: 15,
                          color: LcbColors.primary,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (child != entry.children.last)
              const Divider(height: 1, indent: 14, endIndent: 14),
          ],
        ],
      ],
    ),
  );
}
