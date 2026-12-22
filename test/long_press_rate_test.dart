import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/picture_gesture_area.dart';

Widget _area({
  required VoidCallback onTap,
  required ValueChanged<double> onScroll,
  required VoidCallback onStart,
  required VoidCallback onEnd,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox.expand(
        child: PictureGestureArea(
          onTap: onTap,
          onScroll: onScroll,
          onLongPressStart: onStart,
          onLongPressEnd: onEnd,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('长按画面触发倍速开始，松手触发还原', (tester) async {
    var taps = 0;
    var starts = 0;
    var ends = 0;
    await tester.pumpWidget(
      _area(
        onTap: () => taps++,
        onScroll: (_) {},
        onStart: () => starts++,
        onEnd: () => ends++,
      ),
    );

    final center = tester.getCenter(find.byType(PictureGestureArea));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 600));
    expect(starts, 1, reason: '按住画面应开始临时倍速');
    expect(ends, 0, reason: '还没松手不该还原');

    await gesture.up();
    await tester.pump();
    expect(ends, 1, reason: '松手应还原原倍速');
    expect(taps, 0, reason: '长按后不应再切换控制条');
  });

  testWidgets('短按只切换控制条，不碰倍速', (tester) async {
    var taps = 0;
    var starts = 0;
    var ends = 0;
    await tester.pumpWidget(
      _area(
        onTap: () => taps++,
        onScroll: (_) {},
        onStart: () => starts++,
        onEnd: () => ends++,
      ),
    );

    // An immediate release must stay a tap: no 500ms long-press timeout.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PictureGestureArea)),
    );
    await gesture.up();
    await tester.pump();
    expect(taps, 1);
    expect(starts, 0);
    expect(ends, 0);
  });
}
