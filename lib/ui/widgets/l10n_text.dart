import 'package:flutter/material.dart';

import '../../services/ui_locale.dart';

/// 一段会跟随界面语言变化的文案。
///
/// 只包住"App 自己写的中文"；源站标题、片名、用户上传内容保持原样——那些
/// 是资料，不是界面文案，翻译它们会破坏原样显示。
///
/// 默认简体中文时 [UiLocale.tr] 原样返回，和裸 [Text] 等价；切语言后由
/// [UiLocale.revision] 触发局部重建，不需要整页 setState。
class LText extends StatelessWidget {
  const LText(
    this.source, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
  });

  final String source;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: UiLocale.revision,
      builder: (context, _, __) => Text(
        UiLocale.tr(source),
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        softWrap: softWrap,
      ),
    );
  }
}
