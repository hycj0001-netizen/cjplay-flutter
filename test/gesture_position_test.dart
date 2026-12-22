import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/player/gesture_position.dart';
import 'package:lai_cui_ba/ui/widgets/picture_gesture_area.dart';

void main() {
  test('1.1.9 播放手势位置：左右半边映射与拖动方向', () {
    expect(
      gestureTargetFor('volumeLeft', left: true),
      PlayerGestureTarget.volume,
    );
    expect(
      gestureTargetFor('volumeLeft', left: false),
      PlayerGestureTarget.brightness,
    );
    expect(
      gestureTargetFor('brightnessLeft', left: true),
      PlayerGestureTarget.brightness,
    );
    expect(
      gestureTargetFor('brightnessLeft', left: false),
      PlayerGestureTarget.volume,
    );

    expect(dragVolume(100, -100), greaterThan(100));
    expect(dragVolume(100, 100), lessThan(100));
    expect(dragVolume(150, -1000), 150);
    expect(dragBrightness(0, -100), greaterThan(0));
    expect(dragBrightness(0, 100), lessThan(0));
    expect(dragBrightness(-100, 1000), -100);
  });

  test('换集手势模式：双指开关优先，两个都关时无手势', () {
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: false,
        twoFingerEpisodeSwitch: false,
      ),
      EpisodeSwitchMode.none,
    );
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: true,
        twoFingerEpisodeSwitch: false,
      ),
      EpisodeSwitchMode.singleCenter,
    );
    // 双指开关优先：即使上下滑动也开着，仍只走双指（防误触）。
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: true,
        twoFingerEpisodeSwitch: true,
      ),
      EpisodeSwitchMode.twoFinger,
    );
    // 双指依赖上下滑动换集：上下关着时，双指的残余值不生效。
    expect(
      episodeSwitchModeFor(
        verticalEpisodeSwitch: false,
        twoFingerEpisodeSwitch: true,
      ),
      EpisodeSwitchMode.none,
    );
  });

  test('换集区域：中央 40% 才算，两侧不算', () {
    expect(inEpisodeCenterZone(500, 1000), isTrue);
    expect(inEpisodeCenterZone(300, 1000), isTrue);
    expect(inEpisodeCenterZone(700, 1000), isTrue);
    expect(inEpisodeCenterZone(299, 1000), isFalse);
    expect(inEpisodeCenterZone(701, 1000), isFalse);
  });

  test('换集阈值与方向：上滑下一集、下滑上一集、未达阈值不换', () {
    expect(episodeStepFor(-70), 1);
    expect(episodeStepFor(-100), 1);
    expect(episodeStepFor(70), -1);
    expect(episodeStepFor(100), -1);
    expect(episodeStepFor(-69), 0);
    expect(episodeStepFor(69), 0);
    expect(episodeStepFor(0), 0);
  });

  testWidgets('竖向拖动按按下时的左右半边回报，跨中线不换目标', (tester) async {
    final drags = <PictureVerticalDrag>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: PictureGestureArea(
              onTap: () {},
              onScroll: (_) {},
              onLongPressStart: () {},
              onLongPressEnd: () {},
              onVerticalDrag: drags.add,
            ),
          ),
        ),
      ),
    );

    var gesture = await tester.startGesture(const Offset(100, 200));
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    // 拖过中线，仍按按下时的左半边算。
    await gesture.moveBy(const Offset(700, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(drags, isNotEmpty);
    expect(drags.every((d) => d.left), isTrue);
    expect(drags.any((d) => d.dy < 0), isTrue);

    drags.clear();
    gesture = await tester.startGesture(const Offset(700, 200));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(drags, isNotEmpty);
    expect(drags.every((d) => !d.left), isTrue);
    expect(drags.any((d) => d.dy > 0), isTrue);
  });

  testWidgets('单指拖动回报 center 字段：中央为真、两侧为假', (tester) async {
    final drags = <PictureVerticalDrag>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: PictureGestureArea(
              onTap: () {},
              onScroll: (_) {},
              onLongPressStart: () {},
              onLongPressEnd: () {},
              onVerticalDrag: drags.add,
            ),
          ),
        ),
      ),
    );
    // 测试视口宽约 800：中央 240..560，两侧 <240 / >560。
    var g = await tester.startGesture(const Offset(400, 300));
    await g.moveBy(const Offset(0, -30));
    await tester.pump();
    await g.moveBy(const Offset(0, -30));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(drags, isNotEmpty);
    expect(drags.every((d) => d.center), isTrue);

    drags.clear();
    g = await tester.startGesture(const Offset(60, 300));
    await g.moveBy(const Offset(0, -30));
    await tester.pump();
    await g.moveBy(const Offset(0, -30));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(drags, isNotEmpty);
    expect(drags.every((d) => !d.center), isTrue);
  });

  testWidgets('双指纵滑只走双指通道，不误报单指换集', (tester) async {
    final single = <PictureVerticalDrag>[];
    final multi = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: PictureGestureArea(
              onTap: () {},
              onScroll: (_) {},
              onLongPressStart: () {},
              onLongPressEnd: () {},
              onVerticalDrag: single.add,
              onTwoFingerVerticalDrag: multi.add,
            ),
          ),
        ),
      ),
    );

    // 两根手指先后按下，再一起上滑；Listener 指针计数 >=2 时单指通道应静默。
    final p1 = await tester.startGesture(const Offset(300, 400));
    await tester.pump();
    final p2 = await tester.startGesture(const Offset(500, 400));
    await tester.pump();
    await p1.moveBy(const Offset(0, -30));
    await tester.pump();
    await p2.moveBy(const Offset(0, -30));
    await p1.moveBy(const Offset(0, -30));
    await tester.pump();
    await p2.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(multi, isNotEmpty);
    expect(single, isEmpty);
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();
  });

  testWidgets('双指过程中先抬起一根手指，剩余单指不会误调参数且只通知一次结束', (
    tester,
  ) async {
    final single = <PictureVerticalDrag>[];
    final multi = <double>[];
    var episodeEnds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: PictureGestureArea(
              onTap: () {},
              onScroll: (_) {},
              onLongPressStart: () {},
              onLongPressEnd: () {},
              onVerticalDrag: single.add,
              onTwoFingerVerticalDrag: multi.add,
              onEpisodeDragEnd: () => episodeEnds++,
            ),
          ),
        ),
      ),
    );

    final p1 = await tester.startGesture(const Offset(300, 400));
    await tester.pump();
    final p2 = await tester.startGesture(const Offset(500, 400));
    await tester.pump();
    await p1.moveBy(const Offset(0, -30));
    await tester.pump();
    await p2.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(multi, isNotEmpty);

    // 第二根手指先抬起，第一根主指针仍按着继续移动：本次手势出现过两指，
    // 剩余手指不能再落入单指调音量/亮度通道。
    await p2.up();
    await tester.pump();
    await p1.moveBy(const Offset(0, -50));
    await tester.pump();
    expect(single, isEmpty);
    expect(episodeEnds, 0);

    await p1.up();
    await tester.pumpAndSettle();
    expect(episodeEnds, 1);

    // 所有手指抬起后闩锁清零，下一次单指滑动恢复正常回报。
    final p3 = await tester.startGesture(const Offset(60, 300));
    await tester.pump();
    await p3.moveBy(const Offset(0, -30));
    await tester.pump();
    await p3.moveBy(const Offset(0, -30));
    await tester.pump();
    await p3.up();
    await tester.pumpAndSettle();
    expect(single, isNotEmpty);
  });
}
