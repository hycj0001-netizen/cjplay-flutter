/// 1.1.9 数值滑块弹框：大字当前值 + 滑块 + 刻度说明，可带底部紫色确认按钮。
///
/// 原版 1344×851 截图有两种形态：
/// - 「长按倍速」558×207：大字靠左、整条滑块、五档刻度、底部拖动说明，无按钮；
/// - 「预载时长上限」558×259：大字居中、短滑块、两端标签、紫色「完成」按钮。
/// 两者共用本组件，通过 [stretchSlider] / [confirmLabel] / [footer] 切换。
library;

import 'package:flutter/cupertino.dart' show CupertinoSlider;
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

/// 刻度：`fraction` 是 0..1 的滑块位置，`label` 是该位置下方的文字。
typedef LcbSliderTick = ({double fraction, String label});

class LcbSliderDialog extends StatefulWidget {
  const LcbSliderDialog({
    super.key,
    required this.title,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.ticks,
    this.footer,
    this.confirmLabel,
    this.stretchSlider = true,
    this.centeredValue = false,
    this.onChanged,
  });

  static const valueKey = Key('lcb_slider_dialog_value');
  static const sliderKey = Key('lcb_slider_dialog_slider');
  static const confirmKey = Key('lcb_slider_dialog_confirm');

  final String title;
  final double initialValue;
  final double min;
  final double max;
  final int divisions;
  final String Function(double value) valueLabel;
  final List<LcbSliderTick> ticks;
  final String? footer;
  final String? confirmLabel;
  final bool stretchSlider;
  final bool centeredValue;
  final ValueChanged<double>? onChanged;

  @override
  State<LcbSliderDialog> createState() => _LcbSliderDialogState();
}

class _LcbSliderDialogState extends State<LcbSliderDialog> {
  late double _value = widget.initialValue.clamp(widget.min, widget.max);

  bool get _hasConfirm =>
      widget.confirmLabel != null && widget.confirmLabel!.isNotEmpty;

  void _finish() => Navigator.of(context).pop(_value);

  void _onSliderChanged(double v) {
    setState(() => _value = v);
    // 无确认按钮的原版弹框（长按倍速）边拖边生效，关掉即保留最后值。
    if (!_hasConfirm) widget.onChanged?.call(v);
  }

  Widget _cupertinoSlider({double? width}) => SizedBox(
    width: width,
    child: CupertinoSlider(
      key: LcbSliderDialog.sliderKey,
      value: _value,
      min: widget.min,
      max: widget.max,
      divisions: widget.divisions,
      activeColor: LcbColors.primaryDim,
      onChanged: _onSliderChanged,
    ),
  );

  /// 1.1.9 的整条滑块也是 iOS 风格：白圆钮 28 + 阴影、2px 轨道、无
  /// Material 光晕。外框 502 给 486 轨道（左右各留 8），卡宽 558 时
  /// 轨道正好落在 541..1026；容器最大 502，手机窄屏自动收窄不溢出。
  Widget _slider() => LayoutBuilder(
    builder: (_, constraints) => _cupertinoSlider(
      width: constraints.maxWidth < 502 ? constraints.maxWidth : 502,
    ),
  );

  /// 1.1.9「预载时长上限」的短滑块同样走 CupertinoSlider，外框 176
  /// （轨道 160，左右各留 8），1.1.9 实测轨道正好 199..358。
  Widget _shortSlider() => _cupertinoSlider(width: 176);

  @override
  Widget build(BuildContext context) {
    final buttonText = Theme.of(context).textTheme.labelLarge;
    final slider = widget.stretchSlider ? _slider() : _shortSlider();
    // 居中大字形态（预载时长上限）：1.1.9 量取 28 号、底距 22；
    // 长按倍速形态（左对齐、无确认钮、底注）保持原有 20。
    final centered = widget.centeredValue;

    return LcbDialogShell(
      title: widget.title,
      bottomPadding: centered ? 22 : 20,
      onClose: _hasConfirm ? null : _finish,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: widget.centeredValue
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: centered ? 16 : 12),
          Container(
            key: LcbSliderDialog.valueKey,
            alignment: widget.centeredValue
                ? Alignment.center
                : Alignment.centerLeft,
            padding: widget.centeredValue
                ? EdgeInsets.zero
                : const EdgeInsets.only(left: 6),
            child: Text(
              widget.valueLabel(_value),
              style: TextStyle(
                fontSize: centered ? LcbType.hero : 30,
                fontWeight: FontWeight.w700,
                color: LcbColors.dialogTitle,
              ),
            ),
          ),
          SizedBox(height: centered ? 7 : 8),
          Align(alignment: Alignment.center, child: slider),
          if (widget.ticks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final t in widget.ticks)
                    Text(
                      t.label,
                      style: TextStyle(
                        fontSize: centered
                            ? LcbType.caption
                            : LcbType.labelSmall,
                        color: centered
                            ? LcbColors.dialogQuiet
                            : LcbColors.sysGray,
                      ),
                    ),
                ],
              ),
            ),
          if (widget.footer != null && widget.footer!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                widget.footer!,
                style: TextStyle(
                  fontSize: LcbType.bodyLarge,
                  color: LcbColors.dialogQuiet,
                ),
              ),
            ),
          if (_hasConfirm) ...[
            SizedBox(height: centered ? 18 : 22),
            Padding(
              // 1.1.9 按钮左右各内缩 22（外壳 16 + 6），宽 514。
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox(
                key: LcbSliderDialog.confirmKey,
                height: 50,
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: LcbColors.primaryDim,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LcbRadius.card),
                    ),
                    // 同输入弹框：Material 按钮要显式继承主题字体。
                    textStyle: TextStyle(
                      fontFamily: buttonText?.fontFamily,
                      fontFamilyFallback: buttonText?.fontFamilyFallback,
                      fontSize: LcbType.section,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: _finish,
                  child: Text(widget.confirmLabel!),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 打开数值滑块弹框，返回最终值（取消/X 在无确认按钮时返回最后值）。
Future<double?> showLcbSliderDialog({
  required BuildContext context,
  required String title,
  required double initialValue,
  required double min,
  required double max,
  required int divisions,
  required String Function(double value) valueLabel,
  required List<LcbSliderTick> ticks,
  String? footer,
  String? confirmLabel,
  bool stretchSlider = true,
  bool centeredValue = false,
  ValueChanged<double>? onChanged,
}) {
  return showRemoteDialog<double>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbSliderDialog(
      title: title,
      initialValue: initialValue,
      min: min,
      max: max,
      divisions: divisions,
      valueLabel: valueLabel,
      ticks: ticks,
      footer: footer,
      confirmLabel: confirmLabel,
      stretchSlider: stretchSlider,
      centeredValue: centeredValue,
      onChanged: onChanged,
    ),
  );
}
