import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/player/boss_key.dart';
import 'package:lai_cui_ba/services/player/keyboard_shortcuts.dart';

void main() {
  test('方向键与 P 各自映射到唯一动作', () {
    expect(playerShortcutFor(LogicalKeyboardKey.arrowUp), PlayerShortcut.volumeUp);
    expect(
      playerShortcutFor(LogicalKeyboardKey.arrowDown),
      PlayerShortcut.volumeDown,
    );
    expect(
      playerShortcutFor(LogicalKeyboardKey.arrowLeft),
      PlayerShortcut.seekBack,
    );
    expect(
      playerShortcutFor(LogicalKeyboardKey.arrowRight),
      PlayerShortcut.seekForward,
    );
    expect(playerShortcutFor(LogicalKeyboardKey.keyP), PlayerShortcut.miniWindow);
    expect(
      playerShortcutFor(LogicalKeyboardKey.space),
      PlayerShortcut.togglePlay,
    );
    expect(
      playerShortcutFor(LogicalKeyboardKey.select),
      PlayerShortcut.togglePlay,
      reason: 'TV 遥控器 OK 键必须能播放/暂停',
    );
  });

  test('其他键不抢：Esc、Enter、Ctrl+K、J/K/L/M 都不是播放动作', () {
    for (final key in [
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.keyK,
      LogicalKeyboardKey.keyJ,
      LogicalKeyboardKey.keyL,
      LogicalKeyboardKey.keyM,
    ]) {
      expect(playerShortcutFor(key), isNull, reason: '$key 不该被播放页吞掉');
    }
  });

  test('老板键只认 Ctrl+Alt+H，单按 H 或少了修饰键都不触发', () {
    expect(isBossKey(LogicalKeyboardKey.keyH, control: true, alt: true), isTrue);
    expect(isBossKey(LogicalKeyboardKey.keyH, control: true, alt: false), isFalse);
    expect(isBossKey(LogicalKeyboardKey.keyH, control: false, alt: true), isFalse);
    expect(isBossKey(LogicalKeyboardKey.keyH, control: false, alt: false), isFalse);
    expect(
      isBossKey(LogicalKeyboardKey.keyB, control: true, alt: true),
      isFalse,
    );
  });

  test('绑定表恰好七个单键，无修饰键', () {
    final bindings = playerShortcutBindings;
    expect(bindings, hasLength(7));
    for (final activator in bindings.keys) {
      final single = activator as SingleActivator;
      expect(
        single.control || single.alt || single.meta || single.shift,
        isFalse,
        reason: '带修饰键的组合留给 shell 与系统全局热键',
      );
    }
  });

  test('老板键在桌面暂停并最小化', () async {
    var pauses = 0;
    var minimizes = 0;
    await triggerBossKey(
      canMinimizeWindow: true,
      onPause: () => pauses++,
      onMinimize: () async => minimizes++,
    );
    expect(pauses, 1);
    expect(minimizes, 1);
  });

  test('老板键在移动端只暂停，绝不碰窗口接口', () async {
    var pauses = 0;
    var minimizes = 0;
    await triggerBossKey(
      canMinimizeWindow: false,
      onPause: () => pauses++,
      onMinimize: () async => minimizes++,
    );
    expect(pauses, 1, reason: '暂停在所有平台都要发生');
    expect(minimizes, 0, reason: 'window_manager 在移动端会抛异常');
  });
}
