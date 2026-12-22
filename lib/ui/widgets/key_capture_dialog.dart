/// 1.1.9「按键捕获」弹框：键盘图标 + 请按下新的快捷键 + 一行说明。
///
/// 原版 1344×851 截图「设置老板键 / 设置摸鱼小窗快捷键」：外壳 558×183，
/// 紫 `#9186C2` 的 CupertinoIcons.keyboard（40px 墨迹 40×23）居中，主提示 16，
/// 次提示 13 号 `#6E6E73`。按下任意键（带修饰键）
/// 立即回传 [ShortcutBinding]，Esc 取消。捕获走 Focus.onKeyEvent，按物理键位
/// 识别，不受中文输入法影响。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;

import '../../services/player/shortcut_binding.dart' show ShortcutBinding;
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart' show showRemoteDialog;

class LcbKeyCaptureDialog extends StatefulWidget {
  const LcbKeyCaptureDialog({
    super.key,
    required this.title,
    required this.hint,
    this.requireModifier = false,
  });

  static const iconKey = Key('lcb_key_capture_dialog_icon');
  static const promptKey = Key('lcb_key_capture_dialog_prompt');
  static const hintKey = Key('lcb_key_capture_dialog_hint');

  final String title;
  final String hint;
  final bool requireModifier;

  @override
  State<LcbKeyCaptureDialog> createState() => _LcbKeyCaptureDialogState();
}

class _LcbKeyCaptureDialogState extends State<LcbKeyCaptureDialog> {
  final FocusNode _node = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    // 单独按修饰键不算一次快捷键，等用户按下真正的主键。
    // 左右两侧修饰键有各自的 logicalKey（controlLeft/altRight 等），
    // 只挡通用 control/alt/shift/meta 会把「Ctrl 自身」误当成主键捕获。
    if (_isModifierKey(key)) {
      return KeyEventResult.handled;
    }
    final kb = HardwareKeyboard.instance;
    final parts = <String>[
      if (kb.isControlPressed) 'Ctrl',
      if (kb.isAltPressed) 'Alt',
      if (kb.isShiftPressed) 'Shift',
      if (kb.isMetaPressed) 'Win',
    ];
    final binding = ShortcutBinding(
      [...parts, _labelOf(key)].join(' + '),
      key.keyId,
    );
    if (widget.requireModifier && !binding.hasModifier) {
      return KeyEventResult.handled;
    }
    Navigator.of(context).pop(binding);
    return KeyEventResult.handled;
  }

  static final Set<LogicalKeyboardKey> _modifierKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };

  bool _isModifierKey(LogicalKeyboardKey key) => _modifierKeys.contains(key);

  /// 展示名用 Flutter 的 keyLabel；`Key A` / `Digit 1` 这类带前缀的收敛成
  /// 最后一个词，和原版 `Ctrl + Alt + H` 的写法一致。
  String _labelOf(LogicalKeyboardKey key) {
    final label = key.keyLabel.trim();
    if (label.startsWith('Key ') && label.length == 5) {
      return label.substring(4);
    }
    if (label.startsWith('Digit ')) {
      return label.substring(6);
    }
    if (label.isEmpty) {
      return '键 ${key.keyId}';
    }
    return label;
  }

  @override
  Widget build(BuildContext context) => LcbDialogShell(
    title: widget.title,
    // 原版外壳 558×183：提示行末到外壳底 18。1.1.9 的键盘图标是
    // CupertinoIcons.keyboard（size 40，墨迹 40×23），顶部留白 20、与提示行
    // 间距 12，保持主提示墨迹仍落在距卡顶 120。
    bottomPadding: 18,
    child: Focus(
      key: const Key('lcb_key_capture_dialog_focus'),
      focusNode: _node,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(height: 20),
          Container(
            key: LcbKeyCaptureDialog.iconKey,
            width: 40,
            height: 40,
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.keyboard,
              size: 40,
              color: LcbColors.primaryDim,
            ),
          ),
          // ignore: prefer_const_constructors
          SizedBox(height: 12),
          Text(
            '请按下新的快捷键',
            key: LcbKeyCaptureDialog.promptKey,
            style: TextStyle(
              fontSize: LcbType.section,
              fontWeight: FontWeight.w600,
              color: LcbColors.dialogTitle,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            widget.hint,
            key: LcbKeyCaptureDialog.hintKey,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: LcbType.bodyLarge,
              color: LcbColors.dialogQuiet,
            ),
          ),
        ],
      ),
    ),
  );
}

Future<ShortcutBinding?> showLcbKeyCaptureDialog({
  required BuildContext context,
  required String title,
  required String hint,
  bool requireModifier = false,
}) {
  return showRemoteDialog<ShortcutBinding>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => LcbKeyCaptureDialog(
      title: title,
      hint: hint,
      requireModifier: requireModifier,
    ),
  );
}
