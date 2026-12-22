/// Whether to paint the 2px purple keyboard-focus ring.
///
/// The ring is TV remote feedback: on a TV you need to see which item the
/// d-pad is on. On a desktop the pointer already shows where you are and the
/// selected item has its own fill, so the ring reads as a stray highlight (the
/// 首页 purple box in the screenshot). Keep the focus *behaviour* everywhere --
/// arrow keys / d-pad still move focus -- and only drop the decoration on
/// desktop platforms. Android stays on (Android TV is the real consumer);
/// desktop is Windows/macOS/Linux.
library;

import 'dart:io' show Platform;

/// Default ring policy. Exposed as a function so tests can state the platform
/// rule explicitly without booting a real device.
bool focusRingVisibleByPlatform() =>
    Platform.isAndroid || Platform.isFuchsia || Platform.isIOS;

/// 1.1.9「电视模式」三态：auto / on / off。默认 auto 保持平台规则不变（零回归）。
/// on 让桌面也画焦点框（盒子没被识别成电视时手动开启，遥控器才看得见落点）；
/// off 在任何平台都不画。全局状态由 main.dart 在启动与设置变化时写入。
String _tvMode = 'auto';

void applyTvMode(String? mode) {
  _tvMode = (mode == 'on' || mode == 'off') ? mode! : 'auto';
}

/// 当前生效的电视模式，供测试断言与诊断。
String get tvMode => _tvMode;

/// Resolves the ring for one widget: an explicit override wins, otherwise the
/// 电视模式策略覆盖平台规则。auto = 平台规则；on/off = 强制显示/隐藏。
bool showFocusRing(bool? override) {
  if (override != null) return override;
  return switch (_tvMode) {
    'on' => true,
    'off' => false,
    _ => focusRingVisibleByPlatform(),
  };
}
