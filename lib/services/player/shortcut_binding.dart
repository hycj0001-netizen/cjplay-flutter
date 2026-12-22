/// 可配置的播放快捷键：显示文字 + 逻辑键 id + 修饰键。
///
/// 只存「label|keyId」两个字段：label 给人看（Ctrl + Alt + H），keyId 用来
/// 还原 [LogicalKeyboardKey]——按名字反查在没有 findKeyByKeyName 的 Flutter
/// 上不可靠，而 keyId 是稳定的不透明整数。修饰键从 label 里读，写出来的
/// label 由 [LcbKeyCaptureDialog] 统一生成，不需要第三份状态。
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show ShortcutActivator, SingleActivator;

class ShortcutBinding {
  const ShortcutBinding(this.label, this.keyId);

  final String label;
  final int keyId;

  /// 逻辑键 id 取自 Flutter `LogicalKeyboardKey.keyH.keyId`（104）与
  /// `.keyP.keyId`（112），用十进制写在 const 里避免依赖 services 常量。
  static const defaultBoss = ShortcutBinding('Ctrl + Alt + H', 104);
  static const defaultFish = ShortcutBinding('P', 112);

  /// 默认老板键用常量 id 不带 flutter/services 依赖之外的计算；普通构造走
  /// [ShortcutBinding.fromKey] 由真实按键给出 id。
  factory ShortcutBinding.fromKey(
    String label,
    LogicalKeyboardKey key,
  ) => ShortcutBinding(label, key.keyId);

  String get storage => '$label|$keyId';

  bool get hasControl => label.contains('Ctrl');
  bool get hasAlt => label.contains('Alt');
  bool get hasShift => label.contains('Shift');
  bool get hasMeta => label.contains('Win');

  bool get hasModifier => hasControl || hasAlt || hasMeta || hasShift;

  ShortcutActivator get activator => SingleActivator(
    LogicalKeyboardKey(keyId),
    control: hasControl,
    alt: hasAlt,
    shift: hasShift,
    meta: hasMeta,
  );

  static ShortcutBinding parse(
    Object? raw, {
    required ShortcutBinding fallback,
  }) {
    if (raw is! String || raw.isEmpty) return fallback;
    final cut = raw.lastIndexOf('|');
    if (cut < 1) return fallback;
    final label = raw.substring(0, cut);
    final id = int.tryParse(raw.substring(cut + 1));
    if (id == null || label.isEmpty) return fallback;
    return ShortcutBinding(label, id);
  }
}
