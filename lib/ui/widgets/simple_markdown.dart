import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'release_notes.dart' show buildNoteSpans;

/// 1.1.9 的 `simple_markdown`：只渲染简介里真会出现的那点 Markdown，
/// 不为一个加粗短语拉进整个 Markdown 引擎。
///
/// 这里是纯展示组件，输入仍然只是源站/TMDB 给的字符串；没有内容就不画任何
/// 占位文字，也不会解析 HTML 或执行链接。链接只显示成「文字 (地址)」。
class SimpleMarkdownText extends StatelessWidget {
  const SimpleMarkdownText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow = TextOverflow.ellipsis,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) {
    final base = style ?? TextStyle(
      fontSize: LcbType.bodyLarge,
      height: 1.62,
      color: LcbColors.text,
    );
    return Text.rich(
      TextSpan(children: buildNoteSpans(text, base)),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
