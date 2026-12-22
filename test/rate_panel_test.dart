import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/rate_panel.dart';

void main() {
  test('倍速档位固定且提示文案不带多余小数', () {
    expect(kPlaybackRateStops, [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]);
    expect(formatPlaybackRate(0.5), '0.5x');
    expect(formatPlaybackRate(0.75), '0.75x');
    expect(formatPlaybackRate(1.0), '1x');
    expect(formatPlaybackRate(1.5), '1.5x');
    expect(formatPlaybackRate(2.0), '2x');
    // 旧连续滑块留下的值吸附到最近的固定档位。
    expect(snapPlaybackRate(1.38), 1.5);
    expect(snapPlaybackRate(0.3), 0.5);
    expect(snapPlaybackRate(2.7), 2.0);
    expect(playbackRateStopIndex(1.38), 4);
  });

  test('倍速浮层选项文案整数档保留一位小数', () {
    expect(formatRateOption(2.0), '2.0x');
    expect(formatRateOption(1.5), '1.5x');
    expect(formatRateOption(1.25), '1.25x');
    expect(formatRateOption(1.0), '1.0x');
    expect(formatRateOption(0.75), '0.75x');
    expect(formatRateOption(0.5), '0.5x');
  });
}
