// 桌面无边框窗口里，画面拖拽是「移动窗口」，不是手机那套调参手势。
//
// 回归点：用户在不最大化的播放窗口里想拖窗口，却被 PictureGestureArea
// 判成纵向调音量/亮度或长按倍速。桌面端必须只发 onPanStart，手机端一行不改。
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/picture_gesture_area.dart';

Widget _area({
  required bool desktop,
  required VoidCallback onPanStart,
  required ValueChanged<PictureVerticalDrag> onVerticalDrag,
  required VoidCallback onLongPressStart,
  required ValueChanged<double> onScroll,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox.expand(
        child: PictureGestureArea(
          desktop: desktop,
          onPanStart: onPanStart,
          onTap: () {},
          onScroll: onScroll,
          onLongPressStart: onLongPressStart,
          onLongPressEnd: () {},
          onVerticalDrag: onVerticalDrag,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('桌面拖画面只移动窗口，不调音量/亮度也不倍速', (tester) async {
    var pans = 0;
    var drags = 0;
    var longPresses = 0;
    await tester.pumpWidget(
      _area(
        desktop: true,
        onPanStart: () => pans++,
        onVerticalDrag: (_) => drags++,
        onLongPressStart: () => longPresses++,
        onScroll: (_) {},
      ),
    );

    final center = tester.getCenter(find.byType(PictureGestureArea));
    final gesture = await tester.startGesture(center);
    // 模拟用户按住画面拖窗口：先在原位停一下（原本会触发长按倍速），
    // 再纵向移动（原本会触发调音量/亮度）。
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(40, -40));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(pans, 1, reason: '桌面拖画面必须移动窗口');
    expect(drags, 0, reason: '桌面拖窗口不能再调音量/亮度');
    expect(longPresses, 0, reason: '桌面按住拖动不能再触发临时倍速');
  });

  testWidgets('桌面按住不拖也不倍速', (tester) async {
    var pans = 0;
    var longPresses = 0;
    await tester.pumpWidget(
      _area(
        desktop: true,
        onPanStart: () => pans++,
        onVerticalDrag: (_) {},
        onLongPressStart: () => longPresses++,
        onScroll: (_) {},
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PictureGestureArea)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(pans, 0, reason: '没移动不该拖动窗口');
    expect(longPresses, 0, reason: '桌面长按倍速已关闭');
  });

  testWidgets('桌面滚轮仍可调音量', (tester) async {
    final scrolls = <double>[];
    await tester.pumpWidget(
      _area(
        desktop: true,
        onPanStart: () {},
        onVerticalDrag: (_) {},
        onLongPressStart: () {},
        onScroll: scrolls.add,
      ),
    );

    final center = tester.getCenter(find.byType(PictureGestureArea));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, 120)),
    );
    await tester.pumpAndSettle();

    expect(scrolls, isNotEmpty, reason: '桌面滚轮调音量要保留');
    expect(scrolls.single, 120);
  });
}
