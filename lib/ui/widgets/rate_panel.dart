/// 播放页「倍速」的可选档位（x）。
///
/// 底栏倍速键弹出的竖向浮层只列这几档：不用在 0.5x–2x 之间拖出 1.38x 这类
/// 难以复现的值，档位文案也能保持整齐的宽度。
const List<double> kPlaybackRateStops = [
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  2.0,
];

/// 倍速文案：整数档不带小数（1x、2x），其余档保留最短小数（0.75x、1.25x）。
String formatPlaybackRate(double rate) {
  if (rate == rate.roundToDouble()) return '${rate.round()}x';
  return '${rate.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '')}x';
}

/// 倍速浮层选项文案：对齐参考图，整数档也保留一位小数（2.0x、1.0x），
/// 其余档最多两位（0.75x、1.25x、1.5x）。
String formatRateOption(double rate) {
  var text = rate.toStringAsFixed(2);
  if (text.endsWith('0')) text = text.substring(0, text.length - 1);
  return '${text}x';
}

/// 离 [rate] 最近的固定档位下标。
int playbackRateStopIndex(double rate) {
  var best = 0;
  for (var i = 1; i < kPlaybackRateStops.length; i++) {
    if ((rate - kPlaybackRateStops[i]).abs() <
        (rate - kPlaybackRateStops[best]).abs()) {
      best = i;
    }
  }
  return best;
}

/// 把任意倍速吸附到最近的固定档位。
double snapPlaybackRate(double rate) =>
    kPlaybackRateStops[playbackRateStopIndex(rate)];
