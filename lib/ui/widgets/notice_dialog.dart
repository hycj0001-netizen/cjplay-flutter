/// 1.1.9 通用提示弹框：标题 + 正文 + 底部整条「知道了」按钮。
///
/// 与 [showLcbConfirmDialog] 共用 [LcbDialogShell]，只保留一个关闭动作。
/// 项目里「打开失败」「未登录」这类纯告知弹框统一走这里，不再各拼 AlertDialog。
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

class LcbNoticeDialog extends StatelessWidget {
  const LcbNoticeDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = '知道了',
  });

  static const messageKey = Key('lcb_notice_dialog_message');
  static const confirmKey = Key('lcb_notice_dialog_confirm');

  final String title;
  final String message;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    final buttonText = Theme.of(context).textTheme.labelLarge;
    return LcbDialogShell(
      title: title,
      bottomPadding: 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Text(
            message,
            key: messageKey,
            style: TextStyle(
              fontSize: LcbType.bodyLarge,
              height: 1.5,
              color: LcbColors.dialogQuiet,
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            key: confirmKey,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: LcbColors.primaryDim,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LcbRadius.card),
                ),
                // Material 按钮的 Material.textStyle 会整体替换 DefaultTextStyle，
                // 这里显式继承主题字体，用户换字体时按钮不能退回默认字形。
                textStyle: TextStyle(
                  fontFamily: buttonText?.fontFamily,
                  fontFamilyFallback: buttonText?.fontFamilyFallback,
                  fontSize: LcbType.section,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(confirmLabel),
            ),
          ),
        ],
      ),
    );
  }
}

/// 打开与 [LcbDialogShell] 同外壳的提示弹框。
Future<void> showLcbNoticeDialog({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = '知道了',
}) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbNoticeDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
    ),
  );
}
