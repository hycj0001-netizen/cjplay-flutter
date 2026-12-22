import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'remote_focusable.dart';

/// 1.1.9 统一搜索框：设置搜索、资源页筛选、我的-收藏搜索共用同一份外壳。
///
/// 实测尺寸：高 49、圆角 14、底色 searchFill；放大镜 17px settingsQuiet，
/// 左内边距 13、图文间距 10；输入/占位文字 16 号；有内容时右侧显示细线 ✕
/// 清除钮（18px `#BFBFC2`），无内容时留 12px 尾部留白。
class LcbSearchField extends StatefulWidget {
  const LcbSearchField({
    super.key,
    required this.query,
    required this.onChanged,
    required this.hintText,
    this.autofocus = false,
    this.fieldKey,
    this.clearKey,
  });

  /// 当前查询词；外部清空（如重置筛选）时输入框同步回空。
  final String query;
  final ValueChanged<String> onChanged;
  final String hintText;
  final bool autofocus;
  final Key? fieldKey;
  final Key? clearKey;

  @override
  State<LcbSearchField> createState() => _LcbSearchFieldState();
}

class _LcbSearchFieldState extends State<LcbSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query,
  );

  @override
  void didUpdateWidget(covariant LcbSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = widget.query.isNotEmpty;
    return Container(
      height: 49,
      decoration: BoxDecoration(
        color: LcbColors.searchFill,
        borderRadius: BorderRadius.circular(LcbRadius.panel),
      ),
      child: Row(
        children: [
          const SizedBox(width: 13),
          Icon(
            CupertinoIcons.search,
            size: 17,
            color: LcbColors.settingsQuiet,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: widget.fieldKey,
              controller: _controller,
              autofocus: widget.autofocus,
              cursorColor: LcbColors.primary,
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: TextStyle(
                  fontSize: LcbType.section,
                  color: LcbColors.fieldHint,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
              style: TextStyle(fontSize: LcbType.section, color: LcbColors.text),
              onChanged: widget.onChanged,
            ),
          ),
          if (hasQuery)
            ClickGestureDetector(
              key: widget.clearKey,
              onTap: _clear,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  CupertinoIcons.clear,
                  size: 18,
                  color: Color(0xFFBFBFC2),
                ),
              ),
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }
}
