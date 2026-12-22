/// 1.1.9 顶栏「评论」抽屉。
///
/// Bangumi / 豆瓣 评论接口目前都没有配置，按硬规则只显示真实空态，
/// 不写死评论、不回落演示数据。外壳与文案取自 1.1.9 app.so UTF-16 明文：
/// 「还没有人评论」「没有找到这部作品的评论」「读取评论不需要登录。」
/// 以及「热度按已加载的排序」「用于查看按时间排序的最新短评。」
library;

import 'package:flutter/material.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import 'remote_focusable.dart';

const commentsDialogShellKey = Key('comments-dialog-shell');
const commentsDialogCloseKey = Key('comments-dialog-close');

Future<void> showCommentsDialog(BuildContext context) => showRemoteDialog<void>(
  context: context,
  builder: (_) => const _CommentsDialog(),
);

class _CommentsDialog extends StatefulWidget {
  const _CommentsDialog();

  @override
  State<_CommentsDialog> createState() => _CommentsDialogState();
}

class _CommentsDialogState extends State<_CommentsDialog> {
  int _source = 0;
  int _sort = 0;

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    title: '评论',
    shellKey: commentsDialogShellKey,
    closeKey: commentsDialogCloseKey,
    bottomPadding: 20,
    child: Padding(
      padding: const EdgeInsets.only(top: LcbDialogShell.titleGap),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _Chip(
                label: 'Bangumi',
                selected: _source == 0,
                onTap: () => setState(() => _source = 0),
              ),
              const SizedBox(width: 8),
              _Chip(
                label: '豆瓣',
                selected: _source == 1,
                onTap: () => setState(() => _source = 1),
              ),
              const Spacer(),
              _SortChip(
                label: '热度',
                selected: _sort == 0,
                onTap: () => setState(() => _sort = 0),
              ),
              const SizedBox(width: 8),
              _SortChip(
                label: '时间',
                selected: _sort == 1,
                onTap: () => setState(() => _sort = 1),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 300,
            decoration: BoxDecoration(
              color: LcbColors.dialogGroup,
              borderRadius: BorderRadius.circular(LcbRadius.panel),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chat_bubble_outline,
                    size: 36,
                    color: LcbColors.fieldHint,
                  ),
                  // ignore: prefer_const_constructors
                  SizedBox(height: 12),
                  Text(
                    '还没有人评论',
                    style: TextStyle(
                      fontSize: LcbType.title,
                      color: LcbColors.dialogQuiet,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ignore: prefer_const_constructors
          SizedBox(height: 14),
          Text(
            '读取评论不需要登录。登录后可用于以后的收藏、进度同步等功能。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: LcbType.caption,
              color: LcbColors.dialogQuiet,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 来源切换胶囊。用透明 GestureDetector 而非 InkWell，避免桌面 hover 灰块。
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? LcbColors.primaryDim : LcbColors.dialogField,
        borderRadius: BorderRadius.circular(LcbRadius.panel),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: LcbType.caption,
          color: selected ? Colors.white : LcbColors.dialogQuiet,
        ),
      ),
    ),
  );
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Text(
      label,
      style: TextStyle(
        fontSize: LcbType.caption,
        color: selected
            ? LcbColors.primaryDim
            : LcbColors.sysGray,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
      ),
    ),
  );
}
