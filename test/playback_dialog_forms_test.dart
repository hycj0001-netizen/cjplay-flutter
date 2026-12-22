import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/player/keyboard_shortcuts.dart';
import 'package:lai_cui_ba/services/player/shortcut_binding.dart';
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/input_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/key_capture_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/slider_dialog.dart';

Widget _host(VoidCallback onTap) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: ElevatedButton(onPressed: onTap, child: const Text('open')),
    ),
  ),
);

Future<void> _open(
  WidgetTester tester,
  Future Function(BuildContext ctx) show,
) async {
  await tester.pumpWidget(
    _host(() => show(tester.element(find.byType(Scaffold)))),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// 与设置页 `_formatRate` 同口径：整数倍速不带 `.0`。
String _rateLabel(double rate) {
  if (rate == rate.roundToDouble()) return '${rate.round()}x';
  return '${rate.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '')}x';
}

void _expectSameActivator(
  ShortcutActivator actual,
  ShortcutActivator expected,
) {
  final a = actual as SingleActivator;
  final b = expected as SingleActivator;
  expect(a.trigger, b.trigger);
  expect(a.control, b.control);
  expect(a.alt, b.alt);
  expect(a.shift, b.shift);
  expect(a.meta, b.meta);
}

void main() {
  testWidgets('1.1.9 八项字幕弹框外壳 558 宽、八行等高', (tester) async {
    await _open(
      tester,
      (ctx) => showLcbChoiceDialog<String>(
        context: ctx,
        title: '打开视频时优先选用的字幕',
        options: [
          for (final s in [
            '跟随片源',
            '简体中文',
            '繁體中文',
            '中文（简繁皆可）',
            'English',
            '日本語',
            '한국어',
            '关闭字幕',
          ])
            (value: s, label: s, hint: null),
        ],
        isCurrent: (v) => v == '跟随片源',
      ),
    );
    final shell = find.byKey(LcbChoiceDialog.shellKey);
    expect(tester.getSize(shell).width, 558);
    // 8 行 × 48.5 + 7 分隔线 + 16+28+15+38 外壳留白 = 492。
    expect(tester.getSize(shell).height, closeTo(492, 1));
    expect(find.byKey(LcbChoiceDialog.dividerKey(6)), findsOneWidget);
    expect(find.byKey(LcbChoiceDialog.dividerKey(7)), findsNothing);
  });

  testWidgets('1.1.9 浏览器 UA 弹框：输入框 + 四预设 + 保存', (tester) async {
    String? result;
    await _open(
      tester,
      (ctx) async => result = await showLcbInputDialog(
        context: ctx,
        title: '浏览器 UA',
        hint: '留空 = 内核默认，如 Mozilla/5.0 (...) Chrome/124...',
        current: '',
        presets: [
          (label: 'Chrome（电脑）', value: 'desktop'),
          (label: 'Chrome（安卓）', value: 'android'),
          (label: 'Safari（iPhone）', value: 'iphone'),
          (label: 'okhttp', value: 'okhttp'),
        ],
      ),
    );
    final inputRect = tester.getRect(find.byKey(LcbInputDialog.inputKey));
    expect(inputRect.height, 48);
    expect(tester.getSize(find.byKey(LcbInputDialog.confirmKey)).height, 50);
    // 预设是按文字宽度自适应的小胶囊，不再拉满整行：每行放得下多个，
    // 便于以后加预设。okhttp 明显比 Chrome 二字串窄。
    final rects = <Rect>[];
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(LcbInputDialog.presetKey(i)), findsOneWidget);
      rects.add(tester.getRect(find.byKey(LcbInputDialog.presetKey(i))));
    }
    for (final rect in rects) {
      expect(rect.width, lessThan(inputRect.width * 0.5),
          reason: '胶囊不应拉满整行');
    }
    expect(rects.last.width, lessThan(rects.first.width),
        reason: '胶囊宽度应随文字自适应');
    final rowCount = rects.map((r) => r.top).toSet().length;
    expect(rowCount, inInclusiveRange(1, 2),
        reason: '胶囊按宽度自适应排布，不应每项独占一行');
    await tester.tap(find.byKey(LcbInputDialog.presetKey(3)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(LcbInputDialog.confirmKey));
    await tester.pumpAndSettle();
    expect(result, 'okhttp');
  });

  testWidgets('1.1.9 长按倍速滑块：五档刻度、无确认按钮、拖动生效', (tester) async {
    final ticks = [0.25, 1.0, 2.0, 3.0, 10.0];
    double? live;
    await _open(
      tester,
      (ctx) => showLcbSliderDialog(
        context: ctx,
        title: '长按倍速',
        initialValue: 2,
        min: 0,
        max: 4,
        divisions: 4,
        valueLabel: (v) => _rateLabel(ticks[v.round()]),
        ticks: [
          for (var i = 0; i < ticks.length; i++)
            (fraction: i / 4, label: _rateLabel(ticks[i])),
        ],
        footer: '拖动滑块设置。3x 以内调得细，往右是 3x 到 10x。',
        onChanged: (v) => live = v,
      ),
    );
    expect(find.text('2x'), findsWidgets);
    expect(find.text('0.25x'), findsOneWidget);
    expect(find.text('1x'), findsOneWidget);
    expect(find.text('10x'), findsOneWidget);
    expect(find.textContaining('拖动滑块设置'), findsOneWidget);
    expect(find.byKey(LcbSliderDialog.confirmKey), findsNothing);
    expect(
      tester.getSize(find.byKey(LcbSliderDialog.valueKey)).height,
      greaterThan(20),
    );

    final slider = find.byKey(LcbSliderDialog.sliderKey);
    final rect = tester.getRect(slider);
    // CupertinoSlider 走横向拖动（原版交互），不是点击轨道直接跳值。
    await tester.drag(slider, Offset(-rect.width * 0.3, 0));
    await tester.pumpAndSettle();
    expect(live, isNotNull);
    expect(find.byKey(LcbSliderDialog.sliderKey), findsOneWidget);
  });

  testWidgets('1.1.9 预载时长滑块：紫色完成按钮、居中大字', (tester) async {
    await _open(
      tester,
      (ctx) => showLcbSliderDialog(
        context: ctx,
        title: '预载时长上限',
        initialValue: 5,
        min: 1,
        max: 100,
        divisions: 99,
        valueLabel: (v) => '${v.round()} 分钟',
        ticks: const [
          (fraction: 0, label: '1 分钟'),
          (fraction: 1, label: '100 分钟'),
        ],
        confirmLabel: '完成',
        stretchSlider: false,
        centeredValue: true,
      ),
    );
    expect(find.text('5 分钟'), findsOneWidget);
    expect(find.text('1 分钟'), findsOneWidget);
    expect(find.text('100 分钟'), findsOneWidget);
    expect(tester.getSize(find.byKey(LcbSliderDialog.confirmKey)).height, 50);
  });

  testWidgets('1.1.9 按键捕获弹框：老板键要修饰键、摸鱼键可单键', (tester) async {
    ShortcutBinding? boss;
    await _open(
      tester,
      (ctx) async => boss = await showLcbKeyCaptureDialog(
        context: ctx,
        title: '设置老板键',
        hint: '要带 Ctrl、Alt 或 Win 中的一个，例如 Ctrl + Alt + H。按 Esc 取消',
        requireModifier: true,
      ),
    );
    expect(find.byKey(LcbKeyCaptureDialog.iconKey), findsOneWidget);
    expect(find.text('请按下新的快捷键'), findsOneWidget);

    // 单键不满足老板键要求，弹框保持打开。
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();
    expect(boss, isNull);
    expect(find.byKey(LcbKeyCaptureDialog.iconKey), findsOneWidget);

    // Ctrl + Alt + H 捕获并回传。
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final captured = boss!;
    expect(captured.label, 'Ctrl + Alt + H');
    expect(captured.keyId, 104);
  });

  test('快捷键绑定从设置还原，默认值与旧常量一致', () {
    _expectSameActivator(bossActivatorFrom(null), bossKeyActivator);
    _expectSameActivator(
      bossActivatorFrom('Ctrl + Alt + B|98'),
      const SingleActivator(LogicalKeyboardKey.keyB, control: true, alt: true),
    );
    // SingleActivator 没有覆写 ==/hashCode，按 Map key 取值永远拿不到；
    // 运行时 CallbackShortcuts 也是遍历 keys 调 accepts，所以这里按 value 找条目。
    final bindings = shortcutBindingsFor(miniWindowKey: 'P|112');
    expect(bindings.length, 7);
    _expectSameActivator(
      bindings.entries
          .singleWhere((e) => e.value == PlayerShortcut.miniWindow)
          .key,
      const SingleActivator(LogicalKeyboardKey.keyP),
    );
    _expectSameActivator(
      bindings.entries
          .singleWhere((e) =>
              e.key is SingleActivator &&
              (e.key as SingleActivator).trigger == LogicalKeyboardKey.select)
          .key,
      const SingleActivator(LogicalKeyboardKey.select),
    );
    final custom = shortcutBindingsFor(miniWindowKey: 'M|109');
    _expectSameActivator(
      custom.entries
          .singleWhere((e) => e.value == PlayerShortcut.miniWindow)
          .key,
      const SingleActivator(LogicalKeyboardKey.keyM),
    );
  });
}
