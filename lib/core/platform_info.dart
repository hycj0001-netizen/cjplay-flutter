import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// 运行时平台的显式枚举。
///
/// 取代散落各处的 `!Platform.isAndroid` 那种「除 Android 外一律当桌面」的
/// 排除式判断——它会把 iOS / Web / Fuchsia 也当成有 window_manager 的桌面
/// 端，一调用就抛 MissingPluginException。这里逐平台白名单声明能力，
/// 未列出的平台走最保守分支（不碰任何平台专属接口）。
enum LcbPlatform {
  windows,
  macos,
  linux,
  android,
  ios,
  fuchsia,
  web,
  unknown,
}

/// 测试缝：widget 测试跑在桌面宿主上，`Platform.*` 恒为 false。
/// 测试可注入目标平台来精确验证能力分派，用完记得复位。
/// 设置 [debugPlatformOverride] 会同时影响 [lcbIsMobilePlatform]。
@visibleForTesting
LcbPlatform? debugPlatformOverride;

/// 只认运行时真实平台，不用 [defaultTargetPlatform]：Flutter 测试默认把
/// 它当成 Android，会让所有桌面设置项在测试里被误判成手机而隐藏。
LcbPlatform detectLcbPlatform() {
  final override = debugPlatformOverride;
  if (override != null) return override;
  // 旧测试缝桥接：布尔的「是否手机」映射成 android / windows，
  // 让设置页、搜索页、播放页在同一个测试里看到一致的平台。
  final mobileOverride = debugMobilePlatformOverride;
  if (mobileOverride != null) {
    return mobileOverride ? LcbPlatform.android : LcbPlatform.windows;
  }
  if (kIsWeb) return LcbPlatform.web;
  if (Platform.isWindows) return LcbPlatform.windows;
  if (Platform.isMacOS) return LcbPlatform.macos;
  if (Platform.isLinux) return LcbPlatform.linux;
  if (Platform.isAndroid) return LcbPlatform.android;
  if (Platform.isIOS) return LcbPlatform.ios;
  if (Platform.isFuchsia) return LcbPlatform.fuchsia;
  return LcbPlatform.unknown;
}

/// 播放页（及窗口相关 UI）的平台能力，逐平台白名单。
///
/// 全部是 pure getter，便于在不启动 media_kit / 窗口通道的测试里验证。
/// 未支持平台一律落到最保守值：不调用 window_manager、不锁横屏。
extension LcbPlatformCapabilities on LcbPlatform {
  /// window_manager 有 MethodChannel 实现、可安全做拖窗 / 最大化 / 小窗 /
  /// 无边框全屏的平台。Android/iOS/Web/Fuchsia 调用会抛 MissingPluginException。
  bool get windowManagement =>
      this == LcbPlatform.windows ||
      this == LcbPlatform.macos ||
      this == LcbPlatform.linux;

  /// 全屏是否走系统栏 + 屏幕转向（移动端）。与 [windowManagement] 互斥：
  /// 桌面改窗口边框，移动端隐藏系统栏并锁横屏。
  bool get systemBarsFullScreen =>
      this == LcbPlatform.android ||
      this == LcbPlatform.ios ||
      this == LcbPlatform.fuchsia;

  /// 触屏手势：竖滑调音量/亮度 + 长按临时倍速。只有确定的触屏设备才注册，
  /// 避免拖窗按压在桌面被误判成调参（见 desktop_picture_gesture_test）。
  ///
  /// Android TV 与手机同属 [LcbPlatform.android]，没有硬件检测手段区分：
  /// TV 无触屏，这些手势注册了也不会触发，因此一并归入 android 是安全的；
  /// TV 的交互走下面的 [keyboardShortcuts]（遥控器发的是 LogicalKeyboardKey）。
  bool get touchGestures =>
      this == LcbPlatform.android ||
      this == LcbPlatform.ios ||
      this == LcbPlatform.fuchsia;

  /// 滚轮调音量：有滚轮/触控板的桌面与 Web。触屏无此事件，注册也无害，
  /// 但显式收口以免和拖窗混在一起。
  bool get wheelVolume =>
      windowManagement || this == LcbPlatform.web || this == LcbPlatform.unknown;

  /// 键盘快捷键：所有平台都挂。手机接蓝牙键盘是真实场景，不该砍掉；
  /// 没有实体键盘时自然不会触发。
  ///
  /// Android TV 遥控器同样发 LogicalKeyboardKey（方向键调音量/进度、确认键
  /// 播放暂停），播放器不依赖触屏也能完整操作——这是 TV 的唯一交互通路。
  bool get keyboardShortcuts => true;
}

/// 手机 / 平板（Android、iOS）。
///
/// 设置页与搜索页用它隐藏桌面专属项、固定手机布局。从 [detectLcbPlatform]
/// 派生，和播放页的能力判断共用同一事实源，避免同一个平台两处判定打架。
bool get lcbIsMobilePlatform {
  final platform = detectLcbPlatform();
  return platform == LcbPlatform.android || platform == LcbPlatform.ios;
}

/// 兼容旧测试缝：设置页/搜索页测试用 `debugMobilePlatformOverride = true`
/// 模拟手机。新代码统一走 [debugPlatformOverride]，这里做桥接。
@visibleForTesting
bool? debugMobilePlatformOverride;
