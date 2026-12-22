/// 1.1.9「自定义 mpv.conf」弹框：标题 + 多行灰色说明 + 多行输入框 + 保存。
///
/// 原版 1344×851 截图：外壳 558 宽，说明文字 #8E8E93 / 13 逐行给出写法示例，
/// 输入框 #EFEFF2 多行（约 150 高）、placeholder `key=value`，底部整条紫色
/// 保存按钮 #9186C2 高 50。与 [LcbInputDialog] 的区别是这里无预设胶囊、输入框
/// 多行、说明在上，两者都套同一层 [LcbDialogShell]。
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

class LcbTextAreaDialog extends StatefulWidget {
  const LcbTextAreaDialog({
    super.key,
    required this.title,
    required this.helper,
    required this.hint,
    required this.current,
    this.confirmLabel = '保存',
  });

  static const fieldKey = Key('lcb_text_area_dialog_field');
  static const confirmKey = Key('lcb_text_area_dialog_confirm');

  final String title;
  final String helper;
  final String hint;
  final String current;
  final String confirmLabel;

  @override
  State<LcbTextAreaDialog> createState() => _LcbTextAreaDialogState();
}

class _LcbTextAreaDialogState extends State<LcbTextAreaDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buttonText = Theme.of(context).textTheme.labelLarge;
    return LcbDialogShell(
      title: widget.title,
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          Text(
            widget.helper,
            style: TextStyle(
              fontSize: LcbType.bodyLarge,
              height: 1.45,
              color: LcbColors.sysGray,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: LcbTextAreaDialog.fieldKey,
            controller: _controller,
            maxLines: 7,
            minLines: 7,
            style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: TextStyle(fontSize: LcbType.title, color: LcbColors.textTertiary),
              filled: true,
              fillColor: LcbColors.dialogField,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LcbRadius.card),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LcbRadius.card),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LcbRadius.card),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            key: LcbTextAreaDialog.confirmKey,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: LcbColors.primaryDim,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LcbRadius.card),
                ),
                textStyle: TextStyle(
                  fontFamily: buttonText?.fontFamily,
                  fontFamilyFallback: buttonText?.fontFamilyFallback,
                  fontSize: LcbType.section,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => Navigator.of(context).pop(_controller.text),
              child: Text(widget.confirmLabel),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> showLcbTextAreaDialog({
  required BuildContext context,
  required String title,
  required String helper,
  required String hint,
  required String current,
  String confirmLabel = '保存',
}) {
  return showRemoteDialog<String>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbTextAreaDialog(
      title: title,
      helper: helper,
      hint: hint,
      current: current,
      confirmLabel: confirmLabel,
    ),
  );
}
