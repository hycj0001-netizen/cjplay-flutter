import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/player/focus_navigation.dart';

void main() {
  group('focusMoveFor', () {
    test('上下左右都映射到相邻项', () {
      expect(focusMoveFor(LogicalKeyboardKey.arrowUp), FocusMove.previous);
      expect(focusMoveFor(LogicalKeyboardKey.arrowLeft), FocusMove.previous);
      expect(focusMoveFor(LogicalKeyboardKey.arrowDown), FocusMove.next);
      expect(focusMoveFor(LogicalKeyboardKey.arrowRight), FocusMove.next);
    });

    test('其它键不是焦点移动', () {
      for (final key in [
        LogicalKeyboardKey.keyK,
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.enter,
      ]) {
        expect(focusMoveFor(key), isNull, reason: '$key 不该移动焦点');
      }
    });
  });

  group('isActivateKey', () {
    test('遥控器确认键与桌面回车/空格都能激活', () {
      expect(isActivateKey(LogicalKeyboardKey.select), isTrue);
      expect(isActivateKey(LogicalKeyboardKey.enter), isTrue);
      expect(isActivateKey(LogicalKeyboardKey.space), isTrue);
      expect(isActivateKey(LogicalKeyboardKey.keyK), isTrue);
    });
  });

  group('FocusNavigation', () {
    test('方向键逐项移动，两端停住不回绕', () {
      final nav = FocusNavigation(length: 5);
      expect(nav.index, 0);
      expect(nav.move(FocusMove.previous), 0, reason: '首项向上应停住');
      expect(nav.move(FocusMove.next), 1);
      expect(nav.move(FocusMove.next), 2);
      expect(nav.select, isA<Function>());
      nav.select(4);
      expect(nav.move(FocusMove.next), 4, reason: '末项向下应停住');
      expect(nav.move(FocusMove.previous), 3);
    });

    test('wrap 模式从末项回绕到首项', () {
      final nav = FocusNavigation(length: 3, initial: 2, wrap: true);
      expect(nav.move(FocusMove.next), 0);
      expect(nav.move(FocusMove.previous), 2);
    });

    test('select 越界被忽略', () {
      final nav = FocusNavigation(length: 3, initial: 1);
      nav.select(-1);
      expect(nav.index, 1);
      nav.select(99);
      expect(nav.index, 1);
    });
  });
}
