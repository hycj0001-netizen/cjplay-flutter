/// 1.1.9「播放手势位置」的纯决策：画面左右半边各管音量还是亮度。
///
/// 设置里存 `volumeLeft` / `brightnessLeft` 两个短码；拖动时的 `dy` 为负表示
/// 向上滑（增大），为正表示向下滑（减小）。音量沿用 0..150 的 mpv 区间，
/// 亮度沿用画面调节的 -100..100 百分比，二者都夹住边界。
library;

import 'volume_step.dart' show maxVolume;

enum PlayerGestureTarget { volume, brightness }

/// `left` 是手势开始时落在画面左半边还是右半边。
PlayerGestureTarget gestureTargetFor(String slug, {required bool left}) {
  final brightnessOnLeft = slug == 'brightnessLeft';
  final brightness = left ? brightnessOnLeft : !brightnessOnLeft;
  return brightness
      ? PlayerGestureTarget.brightness
      : PlayerGestureTarget.volume;
}

/// 竖向拖动调音量：一屏约 250px 从 0 拉到 150，向上为加。
double dragVolume(double current, double dy) {
  if (dy == 0) return current;
  return (current - dy * 0.6).clamp(0.0, maxVolume);
}

/// 竖向拖动调画面亮度：一屏约 330px 从 -100 拉到 +100，向上为加。
int dragBrightness(int current, double dy) {
  if (dy == 0) return current;
  return (current - dy * 0.3).round().clamp(-100, 100);
}

/// 换集手势的生效方式。双指开关优先：它打开时单指只保留播放手势（防误触）。
enum EpisodeSwitchMode { none, singleCenter, twoFinger }

EpisodeSwitchMode episodeSwitchModeFor({
  required bool verticalEpisodeSwitch,
  required bool twoFingerEpisodeSwitch,
}) {
  if (!verticalEpisodeSwitch) return EpisodeSwitchMode.none;
  if (twoFingerEpisodeSwitch) return EpisodeSwitchMode.twoFinger;
  return EpisodeSwitchMode.singleCenter;
}

/// 画面中央 40% 为换集区，两侧各 30% 留给音量/亮度。
const double episodeCenterZoneRatio = 0.3;

bool inEpisodeCenterZone(double localX, double width) =>
    localX >= width * episodeCenterZoneRatio &&
    localX <= width * (1 - episodeCenterZoneRatio);

/// 一次换集滑动的触发距离。dy 为负（上滑）= 下一集，正 = 上一集。
const double episodeSwipeThreshold = 70.0;

int episodeStepFor(double accumulatedDy,
        {double threshold = episodeSwipeThreshold}) =>
    accumulatedDy <= -threshold ? 1 : (accumulatedDy >= threshold ? -1 : 0);
