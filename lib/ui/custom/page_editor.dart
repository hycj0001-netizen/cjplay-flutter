import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../services/app_icons.dart';
import '../../services/icon_packs.dart' show IconPackException;
import '../../services/spider_client.dart';
import '../../services/tmdb.dart';
import '../../services/widgets/widget_center.dart';
import '../../services/widgets/widget_models.dart';
import 'section_wizard.dart';
import '../widgets/icon_picker_dialogs.dart'
    show pickIconFile, showIconPackDialog, showIconSourceDialog;
import '../widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'package:lai_cui_ba/ui/widgets/remote_focusable.dart';

/// 1.1.9 的页面编辑器是设置里的子页面，右上 ✓ 保存。
/// 老调用方仍可用 [showPageEditor] 弹框；设置页直接嵌 [PageEditorContent]。
class PageEditorController {
  Future<void> Function()? save;
  VoidCallback? onSaved;
}

Future<bool> showPageEditor(
  BuildContext context, {
  CustomPage? page,
}) async {
  final controller = PageEditorController();
  final saved = await showRemoteDialog<bool>(
    context: context,
    barrierColor: const Color(0x60000000),
    builder: (ctx) {
      controller.onSaved = () => Navigator.of(ctx).pop(true);
      return LcbDialogShell(
        title: page == null ? '新建页面' : '编辑页面',
        width: 620,
        bottomPadding: 20,
        child: Padding(
          padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageEditorContent(page: page, controller: controller),
              const SizedBox(height: 16),
              LcbDialogButton(
                label: '保存',
                onPressed: () => controller.save?.call(),
              ),
            ],
          ),
        ),
      );
    },
  );
  return saved ?? false;
}

class PageEditorContent extends StatefulWidget {
  const PageEditorContent({
    super.key,
    this.page,
    this.controller,
    this.embedded = false,
  });

  final CustomPage? page;
  final PageEditorController? controller;

  /// Embedded in a settings sub-page: the shell owns the title and ✓ action.
  final bool embedded;

  @override
  State<PageEditorContent> createState() => _PageEditorState();
}

class _PageEditorState extends State<PageEditorContent> {
  late final TextEditingController _name = TextEditingController(
    text: widget.page?.name ?? '',
  );
  late String _iconId = widget.page?.iconId ?? '';
  late String _iconPath = widget.page?.iconPath ?? '';
  late final bool _translucent = widget.page?.translucent ?? false;
  late CarouselConfig _carousel = widget.page?.carousel ?? const CarouselConfig();
  late List<PageSection> _sections = [
    ...widget.page?.sections ?? const <PageSection>[],
  ];
  late final Future<List<SpiderClass>> _categories = StoreScope.of(
    context,
  ).homeCategoriesReal();
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.controller?.save = _save;
  }

  @override
  void dispose() {
    if (widget.controller?.save == _save) widget.controller?.save = null;
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final page = CustomPage(
      id: widget.page?.id ?? newPageId(),
      name: _name.text.trim(),
      iconId: _iconId,
      iconPath: _iconPath,
      translucent: _translucent,
      carousel: _carousel,
      sections: _sections,
    );
    await WidgetCenter.savePage(StoreScope.of(context), page);
    if (!mounted) return;
    final onSaved = widget.controller?.onSaved;
    if (onSaved != null) {
      onSaved();
      return;
    }
    Navigator.of(context).pop(true);
  }

  /// 原版「页面图标」弹框只有三项：图标包 / 从相册选择 / 从文件选择。
  /// 选中内置图标包后进入 6 列网格；相册与文件都落到本机图片，不造图标 id。
  Future<void> _pickIcon() async {
    final choice = await showIconSourceDialog(context, title: '页面图标');
    if (choice == null || !mounted) return;
    if (choice == '图标包') {
      await _pickPackIcon();
      return;
    }
    await _pickLocalIcon();
  }

  Future<void> _pickPackIcon() async {
    final icons = await loadAppIcons();
    if (!mounted) return;
    final picked = await showIconPackDialog(
      context,
      icons: icons,
      current: _iconId,
    );
    if (picked != null && mounted) setState(() => _iconId = picked);
  }

  /// 「从相册选择」「从文件选择」在桌面端都是选一张本机图片；原版把相册
  /// 与文件分开，桌面没有相册概念，但落盘与持久化走同一条真实路径。
  Future<void> _pickLocalIcon() async {
    try {
      final path = await pickIconFile('widget-page');
      if (path == null || !mounted) return;
      setState(() {
        _iconId = '';
        _iconPath = path;
      });
    } on IconPackException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    }
  }

  /// 原版「页面名称」弹框：输入框带清除、整条紫色「确定」，右上 × 关闭。
  Future<void> _editName() async {
    final picked = await showRemoteDialog<String>(
      context: context,
      builder: (_) => _PageNameDialog(initial: _name.text),
    );
    if (picked == null) return;
    setState(() => _name.text = picked);
  }

  /// 1.1.9 的三个独立弹框依次弹出：选择视图 → 选择数据源 → 配置视图。
  /// 任一步取消就整条作废，绝不带着半截配置落盘。
  Future<PageSection?> _pickSection({
    required List<SpiderClass> categories,
    PageSection? initial,
    bool heroOnly = false,
  }) async {
    final view = heroOnly
        ? SectionView.hero
        : await showViewPicker(context, initial: initial?.view);
    if (view == null || !mounted) return null;
    final choice = await showDataSourcePicker(context, categories: categories);
    if (choice == null || !mounted) return null;
    return showViewConfig(
      context,
      choice: choice,
      view: view,
      initial: initial,
      heroOnly: heroOnly,
    );
  }

  Future<void> _addSection() async {
    final categories = await _categories;
    if (!mounted) return;
    final edited = await _pickSection(categories: categories);
    if (edited == null || !mounted) return;
    setState(() {
      _sections = [..._sections, edited];
      _error = null;
    });
  }

  Future<void> _editSection(int index) async {
    final original = _sections[index];
    final categories = await _categories;
    if (!mounted) return;
    final edited = await _pickSection(
      categories: categories,
      initial: original,
    );
    if (edited == null || !mounted) return;
    setState(() => _sections = [
      for (var i = 0; i < _sections.length; i++)
        if (i == index) edited else _sections[i],
    ]);
  }

  /// 轮播图共用同一套弹框，只是展示方式固定为轮播，不再让用户先选视图。
  Future<void> _editCarousel() async {
    final categories = await _categories;
    if (!mounted) return;
    final edited = await _pickSection(
      categories: categories,
      initial: _carousel.section,
      heroOnly: true,
    );
    if (edited == null || !mounted) return;
    setState(() => _carousel = CarouselConfig(
      enabled: true,
      section: edited.copyWith(view: SectionView.hero),
    ));
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _sections.length) return;
    setState(() {
      final next = [..._sections];
      final item = next.removeAt(index);
      next.insert(target, item);
      _sections = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim().isEmpty ? '新页面' : _name.text.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.embedded) ...[
          Row(
            children: [
              Text(
                widget.page == null ? '新建页面' : '编辑页面',
                style: TextStyle(
                  fontSize: LcbType.section,
                  fontWeight: FontWeight.w700,
                  color: LcbColors.text,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).pop(false),
                icon: Icon(
                  CupertinoIcons.xmark,
                  size: 16,
                  color: LcbColors.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        const _SectionLabel('页面外观'),
        _card([
          _editorRow(
            title: '图标',
            trailing: _PageIconGlyph(iconId: _iconId, iconPath: _iconPath),
            onTap: _pickIcon,
          ),
          _editorRow(title: '名称', value: name, onTap: _editName),
        ]),
        const SizedBox(height: 16),
        const _SectionLabel('轮播图'),
        _card([
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text(
                    '启用轮播图',
                    style: TextStyle(fontSize: LcbType.subtitle, color: LcbColors.text),
                  ),
                  const Spacer(),
                  Switch(
                    value: _carousel.enabled,
                    onChanged: (value) {
                      if (!value) {
                        // 关闭是纯状态切换，不需要数据源。
                        setState(
                          () => _carousel = _carousel.copyWith(enabled: false),
                        );
                        return;
                      }
                      // 打开时联动选数据源：_editCarousel 只在选成功才置
                      // enabled=true，取消弹框就停在关闭，绝不留下空轮播。
                      _editCarousel();
                    },
                  ),
                ],
              ),
            ),
          ),
          if (_carousel.enabled)
            _editorRow(
              title: '数据源',
              value: _carouselLabel(_carousel.section),
              onTap: _editCarousel,
            ),
        ]),
        const SizedBox(height: 16),
        const _SectionLabel('组件'),
        Padding(
padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
          child: Text(
            '点下方 + 新增组件区域：先选展示方式，再选数据来自哪个组件仓库、TMDB 或资源的分类。',
            style: TextStyle(fontSize: LcbType.body, color: LcbColors.settingsQuiet),
          ),
        ),
        for (var i = 0; i < _sections.length; i++) ...[
          _SectionRow(
            section: _sections[i],
            canMoveUp: i > 0,
            canMoveDown: i < _sections.length - 1,
            onEdit: () => _editSection(i),
            onUp: () => _move(i, -1),
            onDown: () => _move(i, 1),
            onDelete: () => setState(() => _sections.removeAt(i)),
          ),
          const SizedBox(height: 6),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(fontSize: LcbType.caption, color: LcbColors.sysRed),
            ),
          ),
        const SizedBox(height: 18),
        Center(
          child: ClickGestureDetector(
            onTap: _addSection,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: LcbColors.searchFill,
                shape: BoxShape.circle,
              ),
              child: Icon(
                CupertinoIcons.add,
                size: 18,
                color: LcbColors.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(List<Widget> rows) => DecoratedBox(
    decoration: BoxDecoration(
      color: LcbColors.card,
      borderRadius: BorderRadius.circular(LcbRadius.panel),
    ),
    child: Column(children: rows),
  );

  Widget _editorRow({
    required String title,
    String? value,
    Widget? trailing,
    required VoidCallback onTap,
  }) => ClickGestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Text(
              title,
              style: TextStyle(fontSize: LcbType.subtitle, color: LcbColors.text),
            ),
            const Spacer(),
            if (value != null)
              Text(
                value,
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  color: LcbColors.settingsQuiet,
                ),
              ),
            if (trailing != null) trailing,
            const SizedBox(width: 4),
            Icon(
              CupertinoIcons.chevron_right,
              size: 15,
              color: LcbColors.chevron,
            ),
          ],
        ),
      ),
    ),
  );
}

/// 页面编辑器「数据源」那一行显示的真实来源名，未选时明说未选择。
String _carouselLabel(PageSection? section) {
  if (section == null) return '未选择';
  return switch (section.source) {
    SectionSource.category => '资源 · ${section.categoryName.isEmpty ? '未选择分类' : section.categoryName}',
    SectionSource.tmdb =>
      'TMDB · ${TmdbPreset.of(section.categoryId).label}',
    SectionSource.widget => section.widgetId.isEmpty
        ? '组件仓库 · 未选择'
        : '组件仓库 · ${section.widgetId}',
  };
}

/// 1.1.9「页面名称」弹框的样式断言锚点。
const pageNameDialogShellKey = Key('page_name_dialog_shell');
const pageNameDialogFieldKey = Key('page_name_dialog_field');

/// 1.1.9「页面名称」弹框：灰底输入框带清除按钮，整条紫色「确定」。
class _PageNameDialog extends StatefulWidget {
  const _PageNameDialog({required this.initial});

  final String initial;

  @override
  State<_PageNameDialog> createState() => _PageNameDialogState();
}

class _PageNameDialogState extends State<_PageNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      shellKey: pageNameDialogShellKey,
      title: '页面名称',
      width: 558,
      bottomPadding: 20,
      child: Padding(
        padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: pageNameDialogFieldKey,
              height: 49,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: LcbColors.dialogField,
                borderRadius: BorderRadius.circular(LcbRadius.field),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (_controller.text.isNotEmpty)
                    ClickGestureDetector(
                      onTap: () => setState(() => _controller.clear()),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.cancel,
                          size: 16,
                          color: LcbColors.settingsQuiet,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            LcbDialogButton(
              label: '确定',
              onPressed: () =>
                  Navigator.of(context).pop(_controller.text.trim()),
            ),
          ],
        ),
      ),
    );
  }
}

/// 编辑器「图标」行右侧的真实预览：本机图片优先，其次内置包，最后四宫格。
class _PageIconGlyph extends StatelessWidget {
  const _PageIconGlyph({required this.iconId, required this.iconPath});

  final String iconId;
  final String iconPath;

  @override
  Widget build(BuildContext context) {
    if (iconPath.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(LcbRadius.xs),
        child: Image.file(
          File(iconPath),
          width: 20,
          height: 20,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const _DefaultIconGlyph(),
        ),
      );
    }
    if (iconId.isNotEmpty) {
      return Image.asset(
        'assets/app_icons/$iconId.webp',
        width: 20,
        height: 20,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const _DefaultIconGlyph(),
      );
    }
    return const _DefaultIconGlyph();
  }
}

class _DefaultIconGlyph extends StatelessWidget {
  const _DefaultIconGlyph();

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.square_grid_2x2,
    size: 16,
    color: LcbColors.settingsQuiet,
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      text,
      style: TextStyle(fontSize: LcbType.caption, color: LcbColors.textSecondary),
    ),
  );
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.section,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onEdit,
    required this.onUp,
    required this.onDown,
    required this.onDelete,
  });

  final PageSection section;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onEdit;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final title = section.title.trim().isEmpty
        ? section.categoryName
        : section.title.trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: LcbColors.card,
        borderRadius: BorderRadius.circular(LcbRadius.control),
      ),
      child: Row(
        children: [
          Expanded(
            child: RemoteGestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onEdit,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? '未命名区域' : title,
                    style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.text),
                  ),
                  Text(
                    '${section.view.label} · ${section.source.label}',
                    style: TextStyle(
                      fontSize: LcbType.label,
                      color: LcbColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          _iconButton(CupertinoIcons.up_arrow, onUp, canMoveUp),
          _iconButton(CupertinoIcons.down_arrow, onDown, canMoveDown),
          _iconButton(CupertinoIcons.trash, onDelete, true),
        ],
      ),
    );
  }

  Widget _iconButton(IconData icon, VoidCallback onTap, bool enabled) =>
      IconButton(
        onPressed: enabled ? onTap : null,
        icon: Icon(icon, size: 15),
        splashRadius: 14,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      );
}

