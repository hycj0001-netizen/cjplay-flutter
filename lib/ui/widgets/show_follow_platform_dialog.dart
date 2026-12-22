/// 1.1.9「追更平台」弹框：从短剧追更日历右上角 ⇄ 打开。
///
/// 原版三个卡片分组（Trakt / Bangumi / 短剧），每组两行：
///  - 状态行：平台图标 + 名称 + 真实状态说明（未登录 / 已追更等）
///  - 「在 X 里手动搜索」行：放大镜 + 说明 + 右箭头
/// 短剧卡片右侧紫勾表示这部作品已加入短剧追更（真实 store 状态）。
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/short_drama_follow.dart';
import '../../services/store.dart';
import 'detail_action_dialogs.dart' show showTmdbMatchDialog;
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart';

/// 平台弹框的断言锚点。
const followPlatformShellKey = Key('follow_platform_shell');
const followPlatformCloseKey = Key('follow_platform_close');
const followPlatformShortCheckKey = Key('follow_platform_short_check');

Future<void> showFollowPlatformDialog(
  BuildContext context, {
  required MediaItem item,
  required AppStore store,
}) => showRemoteDialog<void>(
  context: context,
  builder: (_) => _FollowPlatformDialog(item: item, store: store),
);

class _FollowPlatformDialog extends StatelessWidget {
  const _FollowPlatformDialog({required this.item, required this.store});

  final MediaItem item;
  final AppStore store;

  String _status(FollowPlatform platform) {
    final account = store.followAccount(platform);
    if (account == null) return '还没有登录（设置 → 账号管理）';
    final follows = store.follows.where((f) => f.platform == platform).length;
    return '已登录 ${account.username} · 追更 $follows 部';
  }

  Widget _card({
    required IconData icon,
    required Color iconColor,
    required Color iconBackground,
    required String name,
    required String status,
    required VoidCallback onManualSearch,
    Widget? trailing,
  }) => Container(
    decoration: BoxDecoration(
      color: LcbColors.dialogGroup,
      borderRadius: BorderRadius.circular(LcbRadius.panel),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          ListTile(
            dense: true,
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: iconBackground,
              child: Icon(icon, size: 16, color: iconColor),
            ),
            title: Text(
              name,
              style: TextStyle(
                fontSize: LcbType.title,
                fontWeight: FontWeight.w600,
                color: LcbColors.text,
              ),
            ),
            subtitle: Text(
              status,
              style: TextStyle(
                fontSize: LcbType.label,
                color: LcbColors.textSecondary,
              ),
            ),
            trailing: trailing,
          ),
          Divider(
            height: 1,
            thickness: 1,
            indent: 52,
            endIndent: 12,
            color: LcbColors.cardDivider,
          ),
          ListTile(
            dense: true,
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: LcbColors.quietLabel,
              // ignore: prefer_const_constructors
              child: Icon(Icons.search, size: 16, color: Colors.white),
            ),
            title: Text(
              '在 $name 里手动搜索',
              style: TextStyle(
                fontSize: LcbType.title,
                fontWeight: FontWeight.w600,
                color: LcbColors.text,
              ),
            ),
            subtitle: Text(
              '自动匹配不对时，自己指定作品',
              style: TextStyle(fontSize: LcbType.label, color: LcbColors.textSecondary),
            ),
            trailing: Icon(
              Icons.chevron_right,
              size: 18,
              color: LcbColors.textSecondary,
            ),
            onTap: onManualSearch,
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final shortFollowed = store.isShortDramaFollowed(
      ShortDramaFollow.keyOf(item),
    );
    return LcbDialogShell(
      shellKey: followPlatformShellKey,
      closeKey: followPlatformCloseKey,
      title: '追更平台',
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          _card(
            icon: Icons.check,
            iconColor: Colors.white,
            iconBackground: const Color(0xFFFF3B30),
            name: 'Trakt',
            status: _status(FollowPlatform.trakt),
            onManualSearch: () {
              Navigator.of(context).pop();
              showTmdbMatchDialog(
                context,
                item.title,
                store: store,
                tmdbApiKey: store.settings.tmdbApiKey,
              );
            },
          ),
          const SizedBox(height: 12),
          _card(
            icon: Icons.tv,
            iconColor: const Color(0xFFFF6B6B),
            iconBackground: const Color(0xFFFFE5E5),
            name: 'Bangumi',
            status: _status(FollowPlatform.bangumi),
            onManualSearch: () {
              Navigator.of(context).pop();
              showTmdbMatchDialog(
                context,
                item.title,
                store: store,
                tmdbApiKey: store.settings.tmdbApiKey,
              );
            },
          ),
          const SizedBox(height: 12),
          _card(
            icon: Icons.play_arrow,
            iconColor: Colors.white,
            iconBackground: const Color(0xFFFF9500),
            name: '短剧',
            status: item.title,
            onManualSearch: () {
              Navigator.of(context).pop();
              showTmdbMatchDialog(
                context,
                item.title,
                store: store,
                tmdbApiKey: store.settings.tmdbApiKey,
              );
            },
            trailing: shortFollowed
                ? Icon(
                    key: followPlatformShortCheckKey,
                    Icons.check,
                    size: 18,
                    color: LcbColors.primary,
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
