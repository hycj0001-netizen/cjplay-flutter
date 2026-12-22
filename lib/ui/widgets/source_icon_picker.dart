import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../models/models.dart';
import '../../services/app_icons.dart';
import '../../services/icon_packs.dart' show IconPackException;
import 'icon_picker_dialogs.dart';

/// 编辑资源 → 源图标。
///
/// 1.1.9 这里和「新建页面 → 图标」共用同一套弹框，只有标题不同：先选
/// 图标包 / 从相册选择 / 从文件选择，再进内置图标包网格。选中即写回 store，
/// 编辑资源弹框背后的卡片随之刷新，不需要额外确认。
Future<void> showSourceIconPicker(
  BuildContext context,
  SourceInfo source,
) async {
  final choice = await showIconSourceDialog(context, title: '自定义源图标');
  if (choice == null || !context.mounted) return;

  final store = StoreScope.of(context);
  if (choice == '图标包') {
    final icons = await loadAppIcons();
    if (!context.mounted) return;
    final iconId = await showIconPackDialog(
      context,
      icons: icons,
      current: source.iconId,
    );
    if (iconId == null || !context.mounted) return;
    await store.setSourceIcon(source.id, iconId, iconPath: '');
    return;
  }

  // 「从相册选择」「从文件选择」在桌面端都是选一张本机图片；原版把相册
  // 与文件分开，桌面没有相册概念，但落盘与持久化走同一条真实路径。
  try {
    final path = await pickIconFile(source.id);
    if (path == null || !context.mounted) return;
    await store.setSourceIcon(source.id, '', iconPath: path);
  } on IconPackException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.message)),
    );
  }
}
