/// 1.1.9「导入徽章包」弹框。
///
/// 原版截图：白底圆角 16 外壳，标题「导入徽章包」+ 右上关闭圆钮；一条
/// 48px 浅灰输入框「徽章包链接（.json）」，下面整条 50px 紫色「导入」按钮。
/// 这里只做界面对齐与原文校验：真正拉取/解析 JSON 包尚未接入，校验通过后
/// 由调用方给诚实提示，绝不假装已经导入。
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

class LcbBadgePackImportDialog extends StatefulWidget {
  const LcbBadgePackImportDialog({super.key});

  static const fieldKey = Key('lcb_badge_pack_import_field');
  static const confirmKey = Key('lcb_badge_pack_import_confirm');
  static const errorKey = Key('lcb_badge_pack_import_error');

  @override
  State<LcbBadgePackImportDialog> createState() =>
      _LcbBadgePackImportDialogState();
}

class _LcbBadgePackImportDialogState extends State<LcbBadgePackImportDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final value = _controller.text.trim();
    setState(() => _error = null);
    if (value.isEmpty) {
      setState(() => _error = '请填写徽章包的链接');
      return;
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.isAbsolute ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !value.toLowerCase().endsWith('.json')) {
      setState(() => _error = '链接返回的不是徽章包（JSON）');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final buttonText = Theme.of(context).textTheme.labelLarge;
    return LcbDialogShell(
      title: '导入徽章包',
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          Container(
            key: LcbBadgePackImportDialog.fieldKey,
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.card),
            ),
            child: TextField(
              autofocus: true,
              controller: _controller,
              maxLines: 1,
              decoration: InputDecoration(
                hintText: '徽章包链接（.json）',
                hintStyle: TextStyle(
                  fontSize: LcbType.title,
                  color: LcbColors.fieldHint,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
            ),
          ),
          if (_error != null)
            Padding(
              key: LcbBadgePackImportDialog.errorKey,
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                _error!,
                style: const TextStyle(
                  fontSize: LcbType.caption,
                  color: Color(0xFFD7000F),
                  height: 1.3,
                ),
              ),
            ),
          const SizedBox(height: 23),
          SizedBox(
            key: LcbBadgePackImportDialog.confirmKey,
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
              onPressed: _confirm,
              child: const Text('导入'),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> showBadgePackImportDialog({required BuildContext context}) =>
    showRemoteDialog<String>(
      context: context,
      barrierColor: const Color(0x78000000),
      builder: (_) => const LcbBadgePackImportDialog(),
    );
