// 平台能力白名单的契约测试。
//
// 回归点：播放页过去用 `!Platform.isAndroid` 做排除式判断，iOS/Web 被当成
// 有 window_manager 的桌面端，一调用就抛 MissingPluginException。现在逐平台
// 显式声明能力，这组测试钉住每个平台能做什么、TV 为什么不需要单独枚举。
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/platform_info.dart';
import 'package:lai_cui_ba/ui/pages/player_page.dart'
    show playerDesktopWindowing;

void main() {
  tearDown(() {
    debugPlatformOverride = null;
    debugMobilePlatformOverride = null;
  });

  group('平台能力白名单', () {
    test('window_manager 只在桌面三端可用', () {
      expect(LcbPlatform.windows.windowManagement, isTrue);
      expect(LcbPlatform.macos.windowManagement, isTrue);
      expect(LcbPlatform.linux.windowManagement, isTrue);
      for (final p in [
        LcbPlatform.android,
        LcbPlatform.ios,
        LcbPlatform.fuchsia,
        LcbPlatform.web,
        LcbPlatform.unknown,
      ]) {
        expect(p.windowManagement, isFalse,
            reason: '$p 没有 window_manager MethodChannel，调用会抛异常');
      }
    });

    test('全屏方式：桌面切窗口边框，其余走系统栏', () {
      for (final p in [
        LcbPlatform.windows,
        LcbPlatform.macos,
        LcbPlatform.linux,
      ]) {
        expect(p.systemBarsFullScreen, isFalse);
      }
      for (final p in [
        LcbPlatform.android,
        LcbPlatform.ios,
        LcbPlatform.fuchsia,
      ]) {
        expect(p.systemBarsFullScreen, isTrue);
      }
      expect(LcbPlatform.web.systemBarsFullScreen, isFalse);
      expect(LcbPlatform.unknown.systemBarsFullScreen, isFalse);
    });

    test('触屏手势只在触屏设备注册，桌面与 Web 关闭', () {
      for (final p in [
        LcbPlatform.android,
        LcbPlatform.ios,
        LcbPlatform.fuchsia,
      ]) {
        expect(p.touchGestures, isTrue);
      }
      for (final p in [
        LcbPlatform.windows,
        LcbPlatform.macos,
        LcbPlatform.linux,
        LcbPlatform.web,
        LcbPlatform.unknown,
      ]) {
        expect(p.touchGestures, isFalse,
            reason: '$p 不该注册纵滑/长按，避免与拖窗或保守默认冲突');
      }
    });

    test('滚轮调音量：桌面与 Web 开，触屏关', () {
      expect(LcbPlatform.windows.wheelVolume, isTrue);
      expect(LcbPlatform.web.wheelVolume, isTrue);
      expect(LcbPlatform.unknown.wheelVolume, isTrue);
      expect(LcbPlatform.android.wheelVolume, isFalse);
      expect(LcbPlatform.ios.wheelVolume, isFalse);
    });

    test('键盘快捷键全平台开启（含 Android TV 遥控器）', () {
      for (final p in LcbPlatform.values) {
        expect(p.keyboardShortcuts, isTrue,
            reason: '$p 可能有蓝牙键盘或遥控器，不能按平台砍掉');
      }
    });

    test('桌面窗口能力与触屏手势互斥（拖窗 vs 调参）', () {
      for (final p in LcbPlatform.values) {
        expect(p.windowManagement && p.touchGestures, isFalse,
            reason: '$p 不能既拖窗又注册纵滑调参');
      }
    });
  });

  group('Android TV 声明', () {
    test('TV 与手机共用 android：无检测手段，触屏手势对其无害', () {
      // 项目无 FEATURE_TELEVISION / UI_MODE_TYPE_TELEVISION 检测，TV 与手机
      // 都是 Platform.isAndroid。TV 无触屏，touchGestures 注册也不触发；
      // 其交互走全平台键盘快捷键，所以不需要单独的 tv 枚举（会是死代码）。
      expect(LcbPlatform.android.touchGestures, isTrue);
      expect(LcbPlatform.android.keyboardShortcuts, isTrue);
      expect(LcbPlatform.values.map((e) => e.name), isNot(contains('tv')));
    });
  });

  group('playerDesktopWindowing 兼容代理', () {
    test('iOS 不再被当成桌面端（旧 !Platform.isAndroid 会误判为 true）', () {
      debugPlatformOverride = LcbPlatform.ios;
      expect(playerDesktopWindowing(), isFalse,
          reason: 'iOS 没有 window_manager，必须走移动端分支');
    });

    test('Android / Web 为非桌面，桌面三端为桌面', () {
      for (final p in [
        LcbPlatform.android,
        LcbPlatform.ios,
        LcbPlatform.web,
        LcbPlatform.fuchsia,
        LcbPlatform.unknown,
      ]) {
        debugPlatformOverride = p;
        expect(playerDesktopWindowing(), isFalse, reason: '$p 不该有窗口能力');
      }
      for (final p in [
        LcbPlatform.windows,
        LcbPlatform.macos,
        LcbPlatform.linux,
      ]) {
        debugPlatformOverride = p;
        expect(playerDesktopWindowing(), isTrue, reason: '$p 有 window_manager');
      }
    });
  });

  group('测试缝桥接', () {
    test('debugPlatformOverride 注入任意平台', () {
      debugPlatformOverride = LcbPlatform.ios;
      expect(detectLcbPlatform(), LcbPlatform.ios);
      expect(detectLcbPlatform().windowManagement, isFalse);
    });

    test('旧 debugMobilePlatformOverride=true 桥接为 android', () {
      debugMobilePlatformOverride = true;
      expect(detectLcbPlatform(), LcbPlatform.android);
      expect(lcbIsMobilePlatform, isTrue);
    });

    test('旧 debugMobilePlatformOverride=false 桥接为 windows', () {
      debugMobilePlatformOverride = false;
      expect(detectLcbPlatform(), LcbPlatform.windows);
      expect(lcbIsMobilePlatform, isFalse);
    });

    test('新缝优先于旧缝', () {
      debugPlatformOverride = LcbPlatform.linux;
      debugMobilePlatformOverride = true;
      expect(detectLcbPlatform(), LcbPlatform.linux);
      expect(lcbIsMobilePlatform, isFalse);
    });

    test('lcbIsMobilePlatform 只认 android/ios', () {
      for (final p in [LcbPlatform.android, LcbPlatform.ios]) {
        debugPlatformOverride = p;
        expect(lcbIsMobilePlatform, isTrue, reason: '$p 是手机平台');
      }
      for (final p in [
        LcbPlatform.windows,
        LcbPlatform.macos,
        LcbPlatform.linux,
        LcbPlatform.fuchsia,
        LcbPlatform.web,
      ]) {
        debugPlatformOverride = p;
        expect(lcbIsMobilePlatform, isFalse, reason: '$p 不是手机平台');
      }
    });
  });
}
