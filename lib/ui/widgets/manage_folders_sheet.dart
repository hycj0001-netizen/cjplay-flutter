import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/store.dart';
import 'confirm_dialog.dart' show showLcbConfirmDialog;
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'remote_focusable.dart';

/// 管理收藏夹弹框的样式断言锚点。
const manageFoldersShellKey = Key('manage_folders_shell');
const manageFoldersCloseKey = Key('manage_folders_close');
const manageFoldersRenameKey = Key('manage_folders_rename');
const manageFoldersDeleteKey = Key('manage_folders_delete');
const manageFoldersCountKey = Key('manage_folders_count');
const folderNameInputKey = Key('folder_name_input');
const folderNameClearKey = Key('folder_name_clear');

/// 管理收藏夹 dialog: lists the folders with rename / delete, and a "新建收藏夹"
/// action that prompts for a name. Wired to the folder glyph on the favourites
/// header. Deleting a folder returns its favourites to the uncategorised pool.
Future<void> showManageFoldersSheet(BuildContext context) {
  return showRemoteDialog<void>(
    context: context,
    builder: (_) => const _ManageFoldersDialog(),
  );
}

/// 原版收藏页第二个图标：直接新建收藏夹。输入弹框走统一 1.1.9 外壳，
/// 这里只负责把真名字交给 store，不自己造一个收藏夹对象。
Future<void> showCreateFolderDialog(BuildContext context) async {
  final name = await showRemoteDialog<String>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => const _CreateFolderDialog(),
  );
  if (name == null || name.isEmpty || !context.mounted) return;
  await StoreScope.of(context).createFavoriteFolder(name);
}

class _CreateFolderDialog extends StatefulWidget {
  const _CreateFolderDialog({
    this.title = '新建收藏夹',
    this.initialName = '',
  });

  static const shellKey = ValueKey('create-folder-dialog');
  static const closeKey = ValueKey('create-folder-close');
  static const inputKey = folderNameInputKey;
  static const confirmKey = ValueKey('create-folder-confirm');
  static const clearKey = folderNameClearKey;

  final String title;
  final String initialName;

  @override
  State<_CreateFolderDialog> createState() => _CreateFolderDialogState();
}

class _CreateFolderDialogState extends State<_CreateFolderDialog> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialName;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(BuildContext context) {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final buttonText = Theme.of(context).textTheme.labelLarge;
    return LcbDialogShell(
      title: widget.title,
      width: 558,
      bottomPadding: 18,
      shellKey: _CreateFolderDialog.shellKey,
      closeKey: _CreateFolderDialog.closeKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          Container(
            key: _CreateFolderDialog.inputKey,
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.control),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    maxLines: 1,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(context),
                    decoration: InputDecoration(
                      hintText: '收藏夹名称',
                      hintStyle: TextStyle(
                        fontSize: LcbType.title,
                        color: LcbColors.fieldHint,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    style: TextStyle(
                      fontSize: LcbType.title,
                      color: LcbColors.dialogTitle,
                    ),
                  ),
                ),
                if (_controller.text.isNotEmpty)
                  ClickGestureDetector(
                    key: _CreateFolderDialog.clearKey,
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _controller.clear()),
                    child: Icon(
                      Icons.cancel,
                      size: 18,
                      color: LcbColors.fieldHint,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 17),
          SizedBox(
            key: _CreateFolderDialog.confirmKey,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: LcbColors.primaryDim,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LcbRadius.control),
                ),
                textStyle: TextStyle(
                  fontFamily: buttonText?.fontFamily,
                  fontFamilyFallback: buttonText?.fontFamilyFallback,
                  fontSize: LcbType.section,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => _submit(context),
              child: const Text('确定'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ManageFoldersDialog extends StatefulWidget {
  const _ManageFoldersDialog();

  @override
  State<_ManageFoldersDialog> createState() => _ManageFoldersDialogState();
}

class _ManageFoldersDialogState extends State<_ManageFoldersDialog> {
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final folders = store.favoriteFolders;
    final counts = <String, int>{
      for (final f in folders)
        f.id: store.favorites.where((e) => e.folderId == f.id).length,
    };

    return LcbDialogShell(
      title: '管理收藏夹',
      shellKey: manageFoldersShellKey,
      closeKey: manageFoldersCloseKey,
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          if (folders.isEmpty)
            Padding(
padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '还没有收藏夹',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.settingsQuiet),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: LcbColors.dialogGroup,
                borderRadius: BorderRadius.circular(LcbRadius.panel),
              ),
              child: ReorderableListView.builder(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                padding: EdgeInsets.zero,
                itemCount: folders.length,
                onReorderItem: store.reorderFavoriteFolder,
                itemBuilder: (_, i) {
                  final folder = folders[i];
                  return _FolderRow(
                    key: ValueKey(folder.id),
                    index: i,
                    folder: folder,
                    count: counts[folder.id] ?? 0,
                    onRename: () => _rename(store, folder),
                    onDelete: () => _delete(store, folder, counts[folder.id] ?? 0),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _rename(AppStore store, FavoriteFolder folder) async {
    final name = await showRemoteDialog<String>(
      context: context,
      barrierColor: const Color(0x78000000),
      builder: (_) => _CreateFolderDialog(
        title: '重命名',
        initialName: folder.name,
      ),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    await store.renameFavoriteFolder(folder.id, name.trim());
  }

  Future<void> _delete(
    AppStore store,
    FavoriteFolder folder,
    int count,
  ) async {
    final ok = await showLcbConfirmDialog(
      context: context,
      title: '删除“${folder.name}”?',
      message: '里面的 $count 部收藏会一起移除。',
      confirmLabel: '删除',
    );
    if (ok != true || !context.mounted) return;
    await store.deleteFavoriteFolder(folder.id);
  }
}

/// 1.1.9 管理收藏夹的一行：灰色拖拽手柄 + 名称 + 真实作品数 + 铅笔 + 红垃圾桶。
/// 拖拽手柄走 ReorderableListView.dragHandle，真能改顺序并持久化。
class _FolderRow extends StatelessWidget {
  const _FolderRow({
    super.key,
    required this.index,
    required this.folder,
    required this.count,
    required this.onRename,
    required this.onDelete,
  });

  final int index;
  final FavoriteFolder folder;
  final int count;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              // ignore: prefer_const_constructors
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                CupertinoIcons.line_horizontal_3,
                size: 16,
                color: LcbColors.fieldHint,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              folder.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: LcbType.title,
                fontWeight: FontWeight.w600,
                color: LcbColors.text,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            key: manageFoldersCountKey,
            style: TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.textSecondary),
          ),
          const SizedBox(width: 8),
          ClickGestureDetector(
            key: manageFoldersRenameKey,
            behavior: HitTestBehavior.opaque,
            onTap: onRename,
            child: Padding(
padding: const EdgeInsets.all(4),
              child: Icon(
                CupertinoIcons.pencil,
                size: 16,
                color: LcbColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 4),
          ClickGestureDetector(
            key: manageFoldersDeleteKey,
            behavior: HitTestBehavior.opaque,
            onTap: onDelete,
            child: Padding(
padding: const EdgeInsets.all(4),
              child: Icon(
                CupertinoIcons.trash,
                size: 16,
                color: LcbColors.sysRed,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
