import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/picture.dart';
import 'package:lai_cui_ba/ui/widgets/picture_panel.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    backgroundColor: Colors.black,
    body: Center(child: child),
  ),
);

void main() {
  testWidgets('画面面板只剩五个调节量，比例不在里面了', (tester) async {
    await tester.pumpWidget(
      _wrap(const PicturePanel(adjust: PictureAdjust.none, onAdjust: _noop)),
    );

    expect(find.text('画面调节'), findsOneWidget);
    expect(find.text('亮度'), findsOneWidget);
    expect(find.text('对比度'), findsOneWidget);
    expect(find.text('饱和度'), findsOneWidget);
    expect(find.text('色相'), findsOneWidget);
    expect(find.text('伽马'), findsOneWidget);
    // 比例已经拆到「比例」按钮下，这里不该再出现一遍。
    expect(find.text('画面比例'), findsNothing);
    for (final m in AspectMode.values) {
      expect(find.text(m.label), findsNothing);
    }
  });

  testWidgets('拖亮度上报新的调节值，其余不变', (tester) async {
    PictureAdjust? next;
    await tester.pumpWidget(
      _wrap(
        PicturePanel(adjust: PictureAdjust.none, onAdjust: (a) => next = a),
      ),
    );

    // 五个 Slider，第一个是亮度。
    final slider = find.byType(Slider).first;
    await tester.drag(slider, const Offset(50, 0));
    await tester.pump();

    expect(next, isNotNull);
    expect(next!.brightness, isNot(0));
    expect(next!.contrast, 0);
    expect(next!.saturation, 0);
  });

  testWidgets('非中性调节时给「恢复原始画面」入口', (tester) async {
    var reset = 0;
    await tester.pumpWidget(
      _wrap(
        PicturePanel(
          adjust: const PictureAdjust(brightness: 30),
          onAdjust: (a) {
            if (a.isNeutral) reset++;
          },
        ),
      ),
    );

    expect(find.text('恢复原始画面'), findsOneWidget);
    await tester.ensureVisible(find.text('恢复原始画面'));
    await tester.pump();
    await tester.tap(find.text('恢复原始画面'));
    expect(reset, 1);
  });

  testWidgets('中性调节时不显示恢复入口', (tester) async {
    await tester.pumpWidget(
      _wrap(const PicturePanel(adjust: PictureAdjust.none, onAdjust: _noop)),
    );

    expect(find.text('恢复原始画面'), findsNothing);
  });

  testWidgets('窗口操作不再重复出现，底部亮度提示也一并移除', (tester) async {
    await tester.pumpWidget(
      _wrap(const PicturePanel(adjust: PictureAdjust.none, onAdjust: _noop)),
    );

    for (final label in ['窗口', '全屏（F）', '小窗播放', '截图', '投屏', '退出投屏']) {
      expect(find.text(label), findsNothing, reason: '画面面板不该再有「$label」');
    }
    expect(find.text('0% 是原始画面；这里的亮度和屏幕亮度分开'), findsNothing);
    // 线路 / 轨道已经并进选集抽屉，不再出现在画面面板。
    expect(find.text('线路与轨道'), findsNothing);
    expect(find.text('切换线路 / 画质 / 音轨'), findsNothing);
  });
}

void _noop(PictureAdjust _) {}
