import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/zip_package.dart';
import 'lcb_dialog_shell.dart' show LcbDialogButton, LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

/// Result of 「选择要导入的配置」: the archive paths the user ticked.
/// An empty list means the user dismissed / cleared and nothing is imported.
typedef ZipImportSelection = List<String>;

/// 原版「选择要导入的配置」底部弹框，居中外壳版（用户定：复用 LcbDialogShell）。
///
/// 标题下是包名 chip（文件夹图标 + 名称 + × 一键清空）、说明行
/// 「找到 N 份配置。包内依赖文件会一起保存。」+「取消全选 / 全选」，
/// 再是每份配置的复选行（标题 `tvbox · tvbox`、副标题 `路径 · N 个站点`），
/// 底部整条「导入 N 份配置」按钮。依赖文件不列出，只提示会一起保存。
class ZipImportDialog extends StatefulWidget {
  const ZipImportDialog({
    super.key,
    required this.packageName,
    required this.configs,
    required this.dependencyCount,
  });

  static const shellKey = Key('zip_import_dialog_shell');
  static const importButtonKey = Key('zip_import_dialog_button');
  static Key configKey(int index) => ValueKey('zip_import_config_$index');

  final String packageName;
  final List<ZipConfigEntry> configs;
  final int dependencyCount;

  @override
  State<ZipImportDialog> createState() => _ZipImportDialogState();
}

class _ZipImportDialogState extends State<ZipImportDialog> {
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    // 原版默认全选所有找到的配置。
    _selected = widget.configs.map((c) => c.path).toSet();
  }

  bool get _allSelected => _selected.length == widget.configs.length;

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected.addAll(widget.configs.map((c) => c.path));
      }
    });
  }

  void _toggle(String path) {
    setState(() {
      if (_selected.contains(path)) {
        _selected.remove(path);
      } else {
        _selected.add(path);
      }
    });
  }

  void _done() {
    // Preserve archive order so the "first config" imported is deterministic.
    final ordered = widget.configs
        .where((c) => _selected.contains(c.path))
        .map((c) => c.path)
        .toList();
    Navigator.of(context).pop<ZipImportSelection>(ordered);
  }

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    shellKey: ZipImportDialog.shellKey,
    title: '选择要导入的配置',
    expand: true,
    flexibleChild: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 包名 chip：文件夹图标 + 名称 + ×（清空全部选择）。
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: LcbColors.searchFill,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_outlined,
                  size: 17, color: LcbColors.textTertiary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.packageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: LcbType.title, color: LcbColors.text),
                ),
              ),
              GestureDetector(
                onTap: () => setState(() => _selected.clear()),
                behavior: HitTestBehavior.opaque,
                child: Icon(Icons.cancel,
                    size: 18, color: LcbColors.textTertiary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 说明 + 全选切换。
        Row(
          children: [
            Expanded(
              child: Text(
                '找到 ${widget.configs.length} 份配置。包内依赖文件会一起保存。',
                style: TextStyle(fontSize: LcbType.body, color: LcbColors.settingsQuiet),
              ),
            ),
            GestureDetector(
              onTap: _toggleAll,
              behavior: HitTestBehavior.opaque,
              child: Text(
                _allSelected ? '取消全选' : '全选',
                style: TextStyle(
                  fontSize: LcbType.body,
                  color: LcbColors.sysRed,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // 配置复选清单。
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < widget.configs.length; i++)
                  _configRow(widget.configs[i], i),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        LcbDialogButton(
          key: ZipImportDialog.importButtonKey,
          label: _selected.isEmpty
              ? '导入 0 份配置'
              : '导入 ${_selected.length} 份配置',
          onPressed: _selected.isEmpty ? null : _done,
        ),
      ],
    ),
  );

  Widget _configRow(ZipConfigEntry config, int index) => GestureDetector(
    key: ZipImportDialog.configKey(index),
    onTap: () => _toggle(config.path),
    behavior: HitTestBehavior.opaque,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  config.label,
                  style: TextStyle(fontSize: LcbType.subtitle, color: LcbColors.text),
                ),
                const SizedBox(height: 4),
                Text(
                  '${config.path} · ${config.siteCount} 个站点',
                  style: TextStyle(
                    fontSize: LcbType.caption,
                    color: LcbColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Checkbox(
            value: _selected.contains(config.path),
            onChanged: (_) => _toggle(config.path),
            activeColor: LcbColors.primaryDim,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    ),
  );
}

/// Opens the picker with the standard remote-dialog route.
Future<ZipImportSelection?> showZipImportDialog(
  BuildContext context, {
  required String packageName,
  required List<ZipConfigEntry> configs,
  required int dependencyCount,
}) =>
    showRemoteDialog<ZipImportSelection>(
      context: context,
      builder: (_) => ZipImportDialog(
        packageName: packageName,
        configs: configs,
        dependencyCount: dependencyCount,
      ),
    );
