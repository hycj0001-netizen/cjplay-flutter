/// 老板键的信号总线。
///
/// shell 收到 Ctrl+Alt+H 后发一次信号，播放器监听并暂停；有窗口能力的平台
/// 再最小化窗口。移动端 / TV 没有 window_manager，不能跟着调桌面接口。
/// 当前构建是应用内热键，窗口藏起来后收不到第二次按键，所以恢复靠用户
/// 点任务栏图标回到应用，再手动点播放——这里不替用户擅自续播。
library;

import 'package:flutter/foundation.dart';

class BossKeyNotifier extends ValueNotifier<int> {
  BossKeyNotifier() : super(0);

  /// 每次按下都递增，播放器靠值变化触发，而不必关心按下次数。
  void fire() => value++;
}

/// 老板键的一次触发。暂停在所有平台都发生，最小化只在 [canMinimizeWindow]
/// 为真时执行——window_manager 在 Android/iOS/Web/Fuchsia 没有实现，
/// 误调会抛 MissingPluginException。抽成纯函数便于反证移动端不会碰窗口接口。
Future<void> triggerBossKey({
  required bool canMinimizeWindow,
  required void Function() onPause,
  required Future<void> Function() onMinimize,
}) async {
  onPause();
  if (canMinimizeWindow) await onMinimize();
}
