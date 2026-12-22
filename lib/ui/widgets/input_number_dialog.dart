/// 1.1.9 数值输入弹框：数字键盘 + 可选单位后缀 + 预设胶囊 + 范围钳制。
///
/// 从片头/片尾时长弹框抽出来：这里填的是整数，优先弹数字键盘、支持回车提交，
/// 可选单位（如「秒」）与预设值集合，以及空值/非法输入和上下限的统一处理。
/// 传入 [LcbNumberInputDialog.showClear] 时，输入框尾部会在有内容时显示清除
/// 按钮（与搜索页顶部搜索栏同款：18px `#BFBFC2` 圆底 + 10px 白色
/// `CupertinoIcons.xmark`，位于单位后缀之前），业务说明由调用方通过
/// [LcbNumberInputDialog.note] 传入。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart' show LcbDialogButton, LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

class LcbNumberInputDialog extends StatefulWidget {
  const LcbNumberInputDialog({
    super.key,
    required this.title,
    required this.hint,
    required this.initialValue,
    this.min = 0,
    this.max,
    this.suffix,
    this.presets = const [],
    this.showClear = false,
    this.maxLength,
    this.note,
    this.emptyValue = 0,
    this.confirmLabel = '保存',
  });

  static const shellKey = Key('lcb_number_input_shell');
  static const fieldKey = Key('lcb_number_input_field');
  static const textFieldKey = Key('lcb_number_input_text_field');
  static const confirmKey = Key('lcb_number_input_confirm');
  static const clearKey = Key('lcb_number_input_clear');
  static Key presetKey(int index) => ValueKey('lcb_number_input_preset_$index');

  final String title;
  final String hint;

  /// 初始值；null 显示为空。
  final int? initialValue;

  /// 允许的最小值，低于它的输入按它处理。
  /// 也决定输入过滤是否允许开头负号：`min < 0` 时允许，否则只收数字。
  final int min;

  /// 允许的最大值；null 表示不设上限。
  final int? max;

  /// 输入框右侧的单位后缀（如「秒」）；null 不显示。
  final String? suffix;

  /// 预设胶囊对应的数值，按钮文字为数值加 [suffix]。
  final List<int> presets;

  /// 是否在输入框尾部显示清除按钮；按钮只在输入框有内容时出现，
  /// 点击清空输入框。
  final bool showClear;

  /// 最多可输入的数字位数（负号不计入）；null 不限制。
  final int? maxLength;

  /// 输入框下方的说明文字；null 不显示。
  final String? note;

  /// 输入为空、非数字时返回的值（之后仍会按 [min]/[max] 钳制）。
  final int emptyValue;

  final String confirmLabel;

  @override
  State<LcbNumberInputDialog> createState() => _LcbNumberInputDialogState();
}

class _LcbNumberInputDialogState extends State<LcbNumberInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue == null ? '' : '${widget.initialValue}',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 留空、非数字按 [LcbNumberInputDialog.emptyValue]，再按上下限钳制。
  int get _value {
    final raw = int.tryParse(_controller.text.trim()) ?? widget.emptyValue;
    final lower = raw < widget.min ? widget.min : raw;
    final max = widget.max;
    return max != null && lower > max ? max : lower;
  }

  void _submit() => Navigator.of(context).pop(_value);

  void _fill(String text) {
    setState(() {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  Widget _preset({
    required Key key,
    required String label,
    required VoidCallback onTap,
  }) {
    return IntrinsicWidth(
      key: key,
      child: SizedBox(
        height: 31,
        child: InkWell(
          borderRadius: BorderRadius.circular(LcbRadius.sheet),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.sheet),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: LcbType.bodyLarge,
                color: LcbColors.dialogFieldText,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _presetLabel(int value) {
    final suffix = widget.suffix;
    return suffix == null || suffix.isEmpty ? '$value' : '$value $suffix';
  }

  @override
  Widget build(BuildContext context) {
    final suffix = widget.suffix;
    final note = widget.note;
    final hasText = _controller.text.isNotEmpty;
    return LcbDialogShell(
      shellKey: LcbNumberInputDialog.shellKey,
      title: widget.title,
      bottomPadding: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          Container(
            key: LcbNumberInputDialog.fieldKey,
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: LcbColors.dialogField,
              borderRadius: BorderRadius.circular(LcbRadius.card),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: LcbNumberInputDialog.textFieldKey,
                    controller: _controller,
                    autofocus: true,
                    maxLines: 1,
                    keyboardType: widget.min < 0
                        ? const TextInputType.numberWithOptions(signed: true)
                        : TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      _IntegerInputFormatter(
                        allowNegative: widget.min < 0,
                        maxDigits: widget.maxLength,
                      ),
                    ],
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(),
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
                    style: TextStyle(
                      fontSize: LcbType.title,
                      color: LcbColors.dialogTitle,
                    ),
                  ),
                ),
                if (widget.showClear && hasText) ...[
                  const SizedBox(width: 2),
                  Semantics(
                    label: '清除',
                    button: true,
                    child: InkWell(
                      key: LcbNumberInputDialog.clearKey,
                      customBorder: const CircleBorder(),
                      onTap: () => _fill(''),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: const BoxDecoration(
                            color: Color(0xFFBFBFC2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            CupertinoIcons.xmark,
                            size: 10,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (suffix != null && suffix.isNotEmpty) ...[
                  const SizedBox(width: 2),
                  Text(
                    suffix,
                    style: TextStyle(
                      fontSize: LcbType.title,
                      color: LcbColors.dialogQuiet,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              note,
              style: TextStyle(
                fontSize: LcbType.caption,
                height: 1.4,
                color: LcbColors.dialogQuiet,
              ),
            ),
          ],
          if (widget.presets.isNotEmpty) ...[
            const SizedBox(height: 17),
            Wrap(
              spacing: 20,
              runSpacing: 21,
              children: [
                for (var i = 0; i < widget.presets.length; i++)
                  _preset(
                    key: LcbNumberInputDialog.presetKey(i),
                    label: _presetLabel(widget.presets[i]),
                    onTap: () => _fill('${widget.presets[i]}'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 23),
          LcbDialogButton(
            key: LcbNumberInputDialog.confirmKey,
            label: widget.confirmLabel,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

/// 只保留 ASCII 数字（`min < 0` 时额外保留开头的负号），中文、字母、符号和
/// 全角数字都会被丢弃；输入过程中的中间态（如单独的负号）允许保留。
/// [maxDigits] 限制数字位数（负号不计入），超出后新输入的字符被丢弃。
class _IntegerInputFormatter extends TextInputFormatter {
  const _IntegerInputFormatter({required this.allowNegative, this.maxDigits});

  final bool allowNegative;
  final int? maxDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final buffer = StringBuffer();
    var cursor = 0;
    var digits = 0;
    final selectionOffset = newValue.selection.baseOffset;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      final code = char.codeUnitAt(0);
      final isDigit = code >= 0x30 && code <= 0x39;
      final isSign = allowNegative && char == '-' && i == 0;
      final maxDigits = this.maxDigits;
      final keep =
          isSign || (isDigit && (maxDigits == null || digits < maxDigits));
      if (keep) {
        if (isDigit) digits++;
        buffer.write(char);
        if (i < selectionOffset) cursor++;
      }
    }
    final filtered = buffer.toString();
    if (filtered == text) return newValue;
    return TextEditingValue(
      text: filtered,
      selection: TextSelection.collapsed(
        offset: cursor.clamp(0, filtered.length),
      ),
    );
  }
}

/// 打开数值输入弹框，返回输入值；取消返回 null。
Future<int?> showLcbNumberInputDialog({
  required BuildContext context,
  required String title,
  required String hint,
  required int? initialValue,
  int min = 0,
  int? max,
  String? suffix,
  List<int> presets = const [],
  bool showClear = false,
  int? maxLength,
  String? note,
  int emptyValue = 0,
  String confirmLabel = '保存',
}) {
  return showRemoteDialog<int>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbNumberInputDialog(
      title: title,
      hint: hint,
      initialValue: initialValue,
      min: min,
      max: max,
      suffix: suffix,
      presets: presets,
      showClear: showClear,
      maxLength: maxLength,
      note: note,
      emptyValue: emptyValue,
      confirmLabel: confirmLabel,
    ),
  );
}
