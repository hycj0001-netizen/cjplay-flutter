/// 1.1.9 清理/删除类确认弹框。
///
/// 白底圆角外壳 + 右上关闭圆钮，底部两枚等宽按钮：左侧浅灰「取消」，
/// 右侧红色危险动作。数据与存储里的「清理 TMDB 缓存」「清空观看历史」
/// 都走这一套，不再各拼一个 AlertDialog。
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart';
import 'remote_dialog_scope.dart' show showRemoteDialog;
import 'remote_focusable.dart';

Future<bool?> showLcbConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  required String confirmLabel,
  bool danger = true,
}) {
  return showRemoteDialog<bool>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbDialogShell(
      title: title,
      bottomPadding: 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) ...[
            const SizedBox(height: 10),
            Text(
              message,
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                height: 1.5,
                color: LcbColors.dialogQuiet,
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _ConfirmButton(
                  label: '取消',
                  color: LcbColors.dialogField,
                  textColor: LcbColors.dialogTitle,
                  onTap: () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ConfirmButton(
                  label: confirmLabel,
                  color: danger
                      ? LcbColors.sysRed
                      : LcbColors.primaryDim,
                  textColor: Colors.white,
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({
    required this.label,
    required this.color,
    required this.textColor,
    required this.onTap,
  });

  final String label;
  final Color color;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClickGestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(LcbRadius.control),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: LcbType.subtitle,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ),
      );
}
