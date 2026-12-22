import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/player/line_auto_switch.dart';

void main() {
  group('失败自动换线路', () {
    test('按顺序挑没试过的下一条，不重挑当前线路', () {
      final attempts = LineAutoSwitch();
      attempts.markTried(0);
      expect(attempts.next(0, 3), 1);

      attempts.markTried(1);
      expect(attempts.next(1, 3), 2);
    });

    test('末条线路之后绕回开头，仍跳过试过的', () {
      final attempts = LineAutoSwitch()
        ..markTried(2)
        ..markTried(0);
      expect(attempts.next(2, 3), 1);
    });

    test('全试完就停下来，不在两条坏线路之间来回跳', () {
      final attempts = LineAutoSwitch()
        ..markTried(0)
        ..markTried(1)
        ..markTried(2);
      expect(attempts.next(0, 3), isNull);
      expect(attempts.next(2, 3), isNull);
      expect(attempts.triedCount, 3);
    });

    test('只有一条线路时没有可换的', () {
      final attempts = LineAutoSwitch()..markTried(0);
      expect(attempts.next(0, 1), isNull);
      expect(attempts.next(0, 0), isNull);
    });

    test('解析不出地址也算死线，自动接上下一条', () {
      final attempts = LineAutoSwitch();
      expect(attempts.nextAfterFailure(0, 4), 1);
      expect(attempts.tried, {0});

      // 第 1 条同样只返回空 url，接着试第 2 条，不回跳到第 0 条。
      expect(attempts.nextAfterFailure(1, 4), 2);
      expect(attempts.tried, {0, 1});
    });

    test('解析失败试完所有线路后停下', () {
      final attempts = LineAutoSwitch();
      expect(attempts.nextAfterFailure(0, 2), 1);
      expect(attempts.nextAfterFailure(1, 2), isNull);
      expect(attempts.tried, {0, 1});
    });

    test('用户手动重新选线路会重置尝试表', () {
      final attempts = LineAutoSwitch()
        ..markTried(0)
        ..markTried(1)
        ..markTried(2);
      expect(attempts.next(0, 3), isNull);

      attempts.reset();
      expect(attempts.triedCount, 0);
      expect(attempts.tried, isEmpty);
      expect(attempts.next(2, 3), 0);
    });
  });
}
