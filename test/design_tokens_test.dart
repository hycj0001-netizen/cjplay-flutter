import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/core/theme.dart';

/// Pins the token values to the numbers they replaced.
///
/// The point is not that these particular numbers are sacred - it is that
/// changing one is a visual decision. 12 -> 14 on `card` moves every poster
/// corner in the app by two pixels, which no test of behaviour would catch.
/// Failing here forces whoever changes a value to say so out loud, and to
/// update this file in the same commit.
void main() {
  group('LcbRadius keeps the values it replaced', () {
    // 6 / 12 / 14 are measured off BieCuiLe 1.1.9 (chip, poster card,
    // settings card). The rest are the nearest step to what the screens had.
    const expected = <String, double>{
      'hairline': 2,
      'xs': 4,
      'chip': 6,
      'sm': 8,
      'control': 10,
      'card': 12,
      'field': 13,
      'panel': 14,
      'sheet': 16,
      'sheetLarge': 28,
    };

    test('values', () {
      expect(LcbRadius.hairline, expected['hairline']);
      expect(LcbRadius.xs, expected['xs']);
      expect(LcbRadius.chip, expected['chip']);
      expect(LcbRadius.sm, expected['sm']);
      expect(LcbRadius.control, expected['control']);
      expect(LcbRadius.card, expected['card']);
      expect(LcbRadius.field, expected['field']);
      expect(LcbRadius.panel, expected['panel']);
      expect(LcbRadius.sheet, expected['sheet']);
      expect(LcbRadius.sheetLarge, expected['sheetLarge']);
    });

    test('card and field stay one pixel apart, as in the original', () {
      // 12 是海报卡，13 是表单输入框。样式基线测试锁定了 13，
      // 说明这不是笔误而是原版的两档；把它们合成一档会偏离复刻。
      expect(LcbRadius.field - LcbRadius.card, 1);
    });

    test('pill is half the height, so buttons stay capsule shaped', () {
      // The literals this replaced: 25 for a 50-high button, 21 for 42,
      // 24 for 48, 3 for the 6-high page dots.
      expect(LcbRadius.pill(50), BorderRadius.circular(25));
      expect(LcbRadius.pill(42), BorderRadius.circular(21));
      expect(LcbRadius.pill(48), BorderRadius.circular(24));
      expect(LcbRadius.pill(6), BorderRadius.circular(3));
    });
  });

  group('LcbType keeps the values it replaced', () {
    test('values', () {
      expect(LcbType.micro, 10);
      expect(LcbType.labelSmall, 11);
      expect(LcbType.label, 11.5);
      expect(LcbType.caption, 12);
      expect(LcbType.body, 12.5);
      expect(LcbType.bodyLarge, 13);
      expect(LcbType.title, 14);
      expect(LcbType.subtitle, 15);
      expect(LcbType.section, 16);
      expect(LcbType.heading, 18);
      expect(LcbType.display, 20);
      expect(LcbType.hero, 28);
    });

    test('body is the size the app actually writes in', () {
      // 12.5 was the most common literal (81 occurrences) yet had no name.
      expect(LcbType.body, 12.5);
      expect(LcbType.body, greaterThan(LcbType.caption));
      expect(LcbType.body, lessThan(LcbType.bodyLarge));
    });
  });

  group('LcbSpace', () {
    test('sits on the 4px grid', () {
      for (final v in [
        LcbSpace.xs,
        LcbSpace.sm,
        LcbSpace.md,
        LcbSpace.lg,
        LcbSpace.xl,
        LcbSpace.xxl,
      ]) {
        expect(v % LcbSpace.grid, 0);
      }
      expect(LcbSpace.grid, 4);
      expect(LcbSpace.half, 2);
    });
  });
}
