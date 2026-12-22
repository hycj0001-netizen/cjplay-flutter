/// 1.1.9 共用图标选择器。
///
/// 「编辑资源 → 源图标」和「新建页面 → 图标」在原版是同一套弹框：三项
/// 浅灰圆角分组 → 图标包 6 列网格，只有标题不同。以前资源侧另写了一套
/// 搜索 + 分组的「更换图标」，这里统一收口，避免两边继续漂移。
library;

import 'package:file_selector/file_selector.dart'
    show XTypeGroup, openFile;
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/app_icons.dart';
import '../../services/icon_packs.dart';
import 'lcb_dialog_shell.dart';
import 'remote_dialog_scope.dart';
import 'remote_focusable.dart';

/// 三项来源弹框。返回「图标包」/「从相册选择」/「从文件选择」。
Future<String?> showIconSourceDialog(
  BuildContext context, {
  required String title,
}) {
  return showRemoteDialog<String>(
    context: context,
    builder: (_) => _IconSourceDialog(title: title),
  );
}

/// 内置派大星图标包的 6 列网格。返回选中的 icon id。
Future<String?> showIconPackDialog(
  BuildContext context, {
  required List<AppIcon> icons,
  required String current,
}) {
  return showRemoteDialog<String>(
    context: context,
    builder: (_) => _IconPackDialog(icons: icons, current: current),
  );
}

/// 「从相册选择 / 从文件选择」共用一条真实落盘路径：复制图片到本机 icons
/// 目录，返回稳定路径。[ownerId] 决定图片归资源还是页面所有。
Future<String?> pickIconFile(String ownerId) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: '图片',
        extensions: ['webp', 'png', 'jpg', 'jpeg', 'gif', 'bmp'],
      ),
    ],
  );
  if (file == null) return null;
  return IconPacks.applyFile(ownerId, file.path);
}

class _IconSourceDialog extends StatelessWidget {
  const _IconSourceDialog({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      title: title,
      width: 460,
      bottomPadding: 20,
      child: Padding(
        padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                color: LcbColors.dialogGroup,
                borderRadius: BorderRadius.circular(LcbRadius.panel),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final label in const [
                    '图标包',
                    '从相册选择',
                    '从文件选择',
                  ]) ...[
                    _SourceChoice(
                      label: label,
                      onTap: () => Navigator.of(context).pop(label),
                    ),
                    if (label != '从文件选择')
                      const Divider(
                        indent: 16,
                        endIndent: 16,
                        height: 1,
                        color: Color(0xFFECECF0),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceChoice extends StatelessWidget {
  const _SourceChoice({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50,
    child: RemoteGestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: TextStyle(fontSize: LcbType.title, color: LcbColors.text),
          ),
        ),
      ),
    ),
  );
}

class _IconPackDialog extends StatefulWidget {
  const _IconPackDialog({required this.icons, required this.current});

  final List<AppIcon> icons;
  final String current;

  @override
  State<_IconPackDialog> createState() => _IconPackDialogState();
}

class _IconPackDialogState extends State<_IconPackDialog> {
  final TextEditingController _search = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icons = widget.icons
        .where(
          (icon) =>
              _filter.isEmpty ||
              icon.name.toLowerCase().contains(_filter) ||
              icon.id.toLowerCase().contains(_filter),
        )
        .toList();
    return LcbDialogShell(
      title: '图标包',
      width: 560,
      bottomPadding: 18,
      child: SizedBox(
        height: 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: LcbDialogShell.titleGap),
            Container(
              width: double.infinity,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFE2E2E6)),
                borderRadius: BorderRadius.circular(LcbRadius.control),
              ),
              child: Text(
                '派大星图标包',
                style: TextStyle(fontSize: LcbType.title, color: LcbColors.text),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              onChanged: (value) =>
                  setState(() => _filter = value.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: '搜索图标名称',
                // ignore: prefer_const_constructors
                prefixIcon: Icon(Icons.search, size: 17),
                filled: true,
                fillColor: LcbColors.dialogGroup,
                isDense: true,
                // ignore: prefer_const_constructors
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  // ignore: prefer_const_constructors
                  borderRadius: BorderRadius.all(Radius.circular(LcbRadius.control)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: icons.isEmpty
                  ? Center(
                      child: Text(
                        '没有找到图标',
                        style: TextStyle(
                          fontSize: LcbType.bodyLarge,
                          color: LcbColors.textSecondary,
                        ),
                      ),
                    )
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 6,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.82,
                      ),
                      itemCount: icons.length,
                      itemBuilder: (context, index) {
                        final icon = icons[index];
                        return _PackIconTile(
                          icon: icon,
                          selected: icon.id == widget.current,
                          onTap: () => Navigator.of(context).pop(icon.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PackIconTile extends StatelessWidget {
  const _PackIconTile({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final AppIcon icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    onTap: onTap,
    child: Container(
      decoration: BoxDecoration(
        color: selected ? LcbColors.primaryContainer : LcbColors.dialogGroup,
        borderRadius: BorderRadius.circular(LcbRadius.card),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(icon.assetPath, width: 40, height: 40, fit: BoxFit.contain),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text(
              icon.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: LcbType.micro,
                color: LcbColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
