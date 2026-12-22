/// 1.1.9「输入 + 预设胶囊 + 保存」弹框。
///
/// 原版 1344×851 截图「浏览器 UA」：外壳 558×297，输入框 `#EFEFF2` 高 48、
/// 预设胶囊两行、底部整条紫色保存按钮 `#9186C2` 高 50。设置页凡是要用户填
/// 一段字符串又给几个一键预设的（UA、自定义配置等）都走这里。
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

/// 一个预设胶囊：`label` 是按钮上显示的文字，`value` 是点它后填进输入框的值。
typedef LcbInputPreset = ({String label, String value});

class LcbInputDialog extends StatefulWidget {
  const LcbInputDialog({
    super.key,
    required this.title,
    required this.hint,
    required this.current,
    required this.presets,
    this.confirmLabel = '保存',
  });

  static const inputKey = Key('lcb_input_dialog_field');
  static const confirmKey = Key('lcb_input_dialog_confirm');
  static Key presetKey(int index) => ValueKey('lcb_input_dialog_preset_$index');

  final String title;
  final String hint;
  final String current;
  final List<LcbInputPreset> presets;
  final String confirmLabel;

  @override
  State<LcbInputDialog> createState() => _LcbInputDialogState();
}

class _LcbInputDialogState extends State<LcbInputDialog> {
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
          Container(
            key: LcbInputDialog.inputKey,
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.card),
            ),
            child: TextField(
              key: const Key('lcb_input_dialog_text_field'),
              controller: _controller,
              autofocus: true,
              maxLines: 1,
              decoration: InputDecoration(
                hintText: widget.hint,
                hintStyle: TextStyle(
                  fontSize: LcbType.title,
                  color: LcbColors.sidebarLabel,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              style: TextStyle(fontSize: LcbType.title, color: LcbColors.dialogTitle),
            ),
          ),
          const SizedBox(height: 17),
          // 外壳 Column 是 stretch，会把满宽紧约束一路传下来。Wrap 里每个
          // 胶囊用 IntrinsicWidth 按文字自适应，才能一行放下多个（原版一行
          // 三个、第二行 okhttp）。SizedBox 只限高、不限宽；胶囊不再拉满整行，
          // 以后加预设也只是继续往行里排，不撑高弹框。
          Wrap(
            spacing: 20,
            runSpacing: 21,
            children: [
              for (var i = 0; i < widget.presets.length; i++)
                IntrinsicWidth(
                  key: LcbInputDialog.presetKey(i),
                  child: SizedBox(
                    height: 31,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(LcbRadius.sheet),
                      onTap: () => setState(
                        () => _controller.text = widget.presets[i].value,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: LcbColors.dialogField,
                          borderRadius: BorderRadius.circular(LcbRadius.sheet),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          widget.presets[i].label,
                          style: TextStyle(
                            fontSize: LcbType.bodyLarge,
                            color: LcbColors.dialogFieldText,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 23),
          SizedBox(
            key: LcbInputDialog.confirmKey,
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
              onPressed: () => Navigator.of(context).pop(_controller.text),
              child: Text(widget.confirmLabel),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> showLcbInputDialog({
  required BuildContext context,
  required String title,
  required String hint,
  required String current,
  required List<LcbInputPreset> presets,
  String confirmLabel = '保存',
}) {
  return showRemoteDialog<String>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbInputDialog(
      title: title,
      hint: hint,
      current: current,
      presets: presets,
      confirmLabel: confirmLabel,
    ),
  );
}
