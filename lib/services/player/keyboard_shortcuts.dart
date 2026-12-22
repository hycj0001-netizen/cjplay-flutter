/// 播放页的键盘快捷键映射。
///
/// 原版从 app.so 能确认的只有「老板键」和「摸鱼小窗快捷键」两项可配置全局热键；
/// 上下键音量、左右键 ±10 秒是用户明确要求补上的播放页操作，不是原版对齐项
/// （见 .workbuddy/memory/topics/parity.md）。
///
/// 这里只做「键 → 动作」的纯映射，副作用留在 PlayerPage：这样键位可以在不
/// 启动真实 mpv 的情况下单测，滚轮/按钮/键盘三条路也能共用同一套动作实现。
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show ShortcutActivator, SingleActivator;

import 'shortcut_binding.dart' show ShortcutBinding;

enum PlayerShortcut {
  volumeUp,
  volumeDown,
  seekBack,
  seekForward,
  miniWindow,
  togglePlay,
}

/// 物理按键按位置识别：[LogicalKeyboardKey] 不会被输入法切换成别的字符，
/// 所以中文输入法开着时方向键与 P 依然有效。
///
/// TV 遥控器的确认键用 [LogicalKeyboardKey.select]（OK 键）走播放/暂停，
/// 与 `isActivateKey` 的「外壳导航确认」语义分开：播放器不需要把 K 当确认。
/// Enter 故意不绑——播放页内有面板输入框，全局 Enter 会被抢走（同外壳
/// RemoteNavFocus 不绑确认键的理由）。
PlayerShortcut? playerShortcutFor(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowUp) return PlayerShortcut.volumeUp;
  if (key == LogicalKeyboardKey.arrowDown) return PlayerShortcut.volumeDown;
  if (key == LogicalKeyboardKey.arrowLeft) return PlayerShortcut.seekBack;
  if (key == LogicalKeyboardKey.arrowRight) return PlayerShortcut.seekForward;
  if (key == LogicalKeyboardKey.keyP) return PlayerShortcut.miniWindow;
  if (key == LogicalKeyboardKey.space) return PlayerShortcut.togglePlay;
  if (key == LogicalKeyboardKey.select) return PlayerShortcut.togglePlay;
  return null;
}

/// 每个动作对应的 `CallbackShortcuts` 绑定。
///
/// 带修饰键的组合（Ctrl+K 搜索、Ctrl+Alt+H 老板键）不在这里：前者属于 shell，
/// 后者走 shell 自己的应用内热键，避免和播放页的焦点范围混在一起。
Map<ShortcutActivator, PlayerShortcut> get playerShortcutBindings =>
    const {
      SingleActivator(LogicalKeyboardKey.arrowUp): PlayerShortcut.volumeUp,
      SingleActivator(LogicalKeyboardKey.arrowDown): PlayerShortcut.volumeDown,
      SingleActivator(LogicalKeyboardKey.arrowLeft): PlayerShortcut.seekBack,
      SingleActivator(LogicalKeyboardKey.arrowRight): PlayerShortcut.seekForward,
      SingleActivator(LogicalKeyboardKey.keyP): PlayerShortcut.miniWindow,
      SingleActivator(LogicalKeyboardKey.space): PlayerShortcut.togglePlay,
      SingleActivator(LogicalKeyboardKey.select): PlayerShortcut.togglePlay,
    };

/// 老板键：Ctrl+Alt+H。
///
/// 当前构建是应用内热键（shell 有焦点时生效），不是原版那种系统全局快捷键；
/// 触发后暂停并最小化，回来时点任务栏图标、手动点播放继续。为什么不注册
/// Win32 全局热键：那要起消息窗口 + 后台 isolate，无法在常驻进程里验证。
bool isBossKey(LogicalKeyboardKey key, {required bool control, required bool alt}) =>
    key == LogicalKeyboardKey.keyH && control && alt;

/// 老板键的默认绑定，供 shell 的 `CallbackShortcuts` 使用。
ShortcutActivator get bossKeyActivator =>
    const SingleActivator(LogicalKeyboardKey.keyH, control: true, alt: true);

/// 从设置里的 `label|keyId` 还原老板键绑定；写坏的值退回 Ctrl+Alt+H。
ShortcutActivator bossActivatorFrom(String? stored) =>
    ShortcutBinding.parse(
      stored,
      fallback: ShortcutBinding.defaultBoss,
    ).activator;

/// 播放页快捷键绑定，摸鱼小窗用设置里的自定义键替换默认 P。
///
/// 其余键（方向键、空格）保持原样：原版只让老板键和摸鱼小窗可自定义。
Map<ShortcutActivator, PlayerShortcut> shortcutBindingsFor({
  required String? miniWindowKey,
}) {
  final mini = ShortcutBinding.parse(
    miniWindowKey,
    fallback: ShortcutBinding.defaultFish,
  ).activator;
  return {
    const SingleActivator(LogicalKeyboardKey.arrowUp): PlayerShortcut.volumeUp,
    const SingleActivator(LogicalKeyboardKey.arrowDown):
        PlayerShortcut.volumeDown,
    const SingleActivator(LogicalKeyboardKey.arrowLeft):
        PlayerShortcut.seekBack,
    const SingleActivator(LogicalKeyboardKey.arrowRight):
        PlayerShortcut.seekForward,
    mini: PlayerShortcut.miniWindow,
    const SingleActivator(LogicalKeyboardKey.space): PlayerShortcut.togglePlay,
    const SingleActivator(LogicalKeyboardKey.select):
        PlayerShortcut.togglePlay,
  };
}
