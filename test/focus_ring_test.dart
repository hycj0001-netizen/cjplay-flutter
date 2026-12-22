import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/ui/widgets/focus_ring.dart';

void main() {
  setUp(() => applyTvMode('auto'));
  tearDown(() => applyTvMode('auto'));

  test('平台默认：Android(TV) 画框，桌面不画', () {
    // 测试宿主是 Windows，属于桌面，默认不画框。
    expect(focusRingVisibleByPlatform(), isFalse,
        reason: 'CI/本机测试跑在桌面，应命中「桌面不画框」分支');
  });

  test('显式覆盖优先于平台默认值', () {
    expect(showFocusRing(true), isTrue);
    expect(showFocusRing(false), isFalse);
    expect(showFocusRing(null), focusRingVisibleByPlatform());
  });

  test('电视模式 auto：跟随平台规则（桌面不画），默认零回归', () {
    applyTvMode('auto');
    expect(tvMode, 'auto');
    expect(showFocusRing(null), focusRingVisibleByPlatform());
    expect(showFocusRing(null), isFalse); // 本机桌面
  });

  test('电视模式 on：桌面也强制画框（盒子未被识别成电视时手动开启）', () {
    applyTvMode('on');
    expect(tvMode, 'on');
    expect(showFocusRing(null), isTrue,
        reason: '手动开启应无视桌面平台规则，强制显示焦点框');
  });

  test('电视模式 off：任何平台强制不画框', () {
    applyTvMode('off');
    expect(tvMode, 'off');
    expect(showFocusRing(null), isFalse);
  });

  test('显式 showRing 覆盖仍优先于电视模式', () {
    applyTvMode('on');
    expect(showFocusRing(false), isFalse,
        reason: 'widget 级显式关闭应压过全局 on');
    applyTvMode('off');
    expect(showFocusRing(true), isTrue,
        reason: 'widget 级显式开启应压过全局 off');
  });

  test('applyTvMode 把非法值归一为 auto', () {
    applyTvMode('garbage');
    expect(tvMode, 'auto');
    applyTvMode(null);
    expect(tvMode, 'auto');
  });
}
