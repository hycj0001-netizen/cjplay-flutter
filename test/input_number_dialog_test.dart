import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/core/theme.dart';
import 'package:lai_cui_ba/ui/widgets/input_number_dialog.dart';

Widget _host(VoidCallback onTap) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: ElevatedButton(onPressed: onTap, child: const Text('open')),
    ),
  ),
);

Future<void> _open(
  WidgetTester tester, {
  required Future<int?> Function(BuildContext ctx) show,
}) async {
  await tester.pumpWidget(
    _host(() => show(tester.element(find.byType(Scaffold)))),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<int?> Function(BuildContext) _skipDurationShow({int? initialValue}) =>
    (ctx) => showLcbNumberInputDialog(
      context: ctx,
      title: '片头时长',
      hint: '每集开头跳过多少秒',
      initialValue: initialValue,
      min: 0,
      max: 900,
      suffix: '秒',
      presets: const [30, 60, 90, 120, 180],
      showClear: true,
      note:
          '留空或填 0 表示不跳；最长 900 秒。超过片长四成的设置不会生效，'
          '以免把正片当成片头跳掉。',
    );

void main() {
  setUp(() => LcbColors.applyTheme(themeMode: 'light'));
  tearDown(() => LcbColors.applyTheme());

  testWidgets('数值弹框：外壳 558、输入行 48、单位后缀、说明与全部预设', (tester) async {
    await _open(tester, show: _skipDurationShow(initialValue: 30));

    expect(find.text('片头时长'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(LcbNumberInputDialog.shellKey)).width,
      558,
    );
    expect(
      tester.getSize(find.byKey(LcbNumberInputDialog.fieldKey)).height,
      48,
    );
    expect(
      tester.getSize(find.byKey(LcbNumberInputDialog.confirmKey)).height,
      50,
    );
    expect(find.text('秒'), findsOneWidget);
    expect(
      find.text(
        '留空或填 0 表示不跳；最长 900 秒。超过片长四成的设置不会生效，'
        '以免把正片当成片头跳掉。',
      ),
      findsOneWidget,
    );
    final field = tester.widget<TextField>(
      find.byKey(LcbNumberInputDialog.textFieldKey),
    );
    expect(field.keyboardType, TextInputType.number);

    expect(find.text('30 秒'), findsOneWidget);
    expect(find.text('60 秒'), findsOneWidget);
    expect(find.text('90 秒'), findsOneWidget);
    expect(find.text('120 秒'), findsOneWidget);
    expect(find.text('180 秒'), findsOneWidget);

    // 清除是输入框尾部的浅灰圆圈叉，位于单位后缀之前。
    final fieldRect = tester.getRect(find.byKey(LcbNumberInputDialog.fieldKey));
    expect(
      find.descendant(
        of: find.byKey(LcbNumberInputDialog.fieldKey),
        matching: find.byKey(LcbNumberInputDialog.clearKey),
      ),
      findsOneWidget,
    );
    final suffixRect = tester.getRect(find.text('秒'));
    final clearRect = tester.getRect(find.byKey(LcbNumberInputDialog.clearKey));
    expect(suffixRect.right, closeTo(fieldRect.right - 16, 0.01));
    expect(clearRect.right, lessThanOrEqualTo(suffixRect.left));
    expect(clearRect.center.dy, closeTo(fieldRect.center.dy, 0.5));
    // 与搜索页顶部搜索栏同款：18px #BFBFC2 圆底 + 10px 白色 xmark。
    final clearCircleFinder = find.descendant(
      of: find.byKey(LcbNumberInputDialog.clearKey),
      matching: find.byType(Container),
    );
    expect(tester.getSize(clearCircleFinder), const Size(18, 18));
    final clearCircle =
        tester.widget<Container>(clearCircleFinder).decoration!
            as BoxDecoration;
    expect(clearCircle.color, const Color(0xFFBFBFC2));
    expect(clearCircle.shape, BoxShape.circle);
    expect(find.byIcon(CupertinoIcons.xmark), findsOneWidget);
    final clearIcon = tester.widget<Icon>(find.byIcon(CupertinoIcons.xmark));
    expect(clearIcon.size, 10);
    expect(clearIcon.color, Colors.white);
    expect(find.text('清除'), findsNothing);
  });

  testWidgets('预设多到换行时，预设整行自然换行，清除仍在输入框尾部', (tester) async {
    await _open(
      tester,
      show: (ctx) => showLcbNumberInputDialog(
        context: ctx,
        title: '数值',
        hint: '请输入',
        initialValue: 120,
        suffix: '秒',
        presets: const [10, 20, 30, 40, 50, 60, 70, 80, 90, 100],
        showClear: true,
      ),
    );

    final firstRect = tester.getRect(
      find.byKey(LcbNumberInputDialog.presetKey(0)),
    );
    final lastRect = tester.getRect(
      find.byKey(LcbNumberInputDialog.presetKey(9)),
    );
    expect(lastRect.top, greaterThan(firstRect.top), reason: '预设应换行');

    // 预设占满整行，清除只在输入框尾部、单位后缀之前，不参与预设排布。
    final fieldRect = tester.getRect(find.byKey(LcbNumberInputDialog.fieldKey));
    final suffixRect = tester.getRect(find.text('秒'));
    final clearRect = tester.getRect(find.byKey(LcbNumberInputDialog.clearKey));
    expect(
      find.descendant(
        of: find.byKey(LcbNumberInputDialog.fieldKey),
        matching: find.byKey(LcbNumberInputDialog.clearKey),
      ),
      findsOneWidget,
    );
    expect(suffixRect.right, closeTo(fieldRect.right - 16, 0.01));
    expect(clearRect.right, lessThanOrEqualTo(suffixRect.left));
    expect(clearRect.top, greaterThanOrEqualTo(fieldRect.top));
    expect(clearRect.bottom, lessThanOrEqualTo(fieldRect.bottom));
  });

  testWidgets('初始值回显，点预设覆盖输入并保存返回对应数值', (tester) async {
    int? result;
    await _open(
      tester,
      show: (ctx) async => result = await showLcbNumberInputDialog(
        context: ctx,
        title: '片尾时长',
        hint: '离结尾多少秒算看完',
        initialValue: 90,
        max: 900,
        suffix: '秒',
        presets: const [30, 60, 90, 120, 180],
        showClear: true,
      ),
    );

    final field = tester.widget<TextField>(
      find.byKey(LcbNumberInputDialog.textFieldKey),
    );
    expect(field.controller!.text, '90');

    // presets[1] = 60
    await tester.tap(find.byKey(LcbNumberInputDialog.presetKey(1)));
    await tester.pump();
    expect(field.controller!.text, '60');

    await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
    await tester.pumpAndSettle();
    expect(result, 60);
  });

  testWidgets('「清除」清空输入，保存按 emptyValue 返回', (tester) async {
    int? result;
    await _open(
      tester,
      show: (ctx) async => result = await showLcbNumberInputDialog(
        context: ctx,
        title: '片头时长',
        hint: '每集开头跳过多少秒',
        initialValue: 30,
        max: 900,
        suffix: '秒',
        showClear: true,
      ),
    );

    expect(find.byKey(LcbNumberInputDialog.clearKey), findsOneWidget);
    await tester.tap(find.byKey(LcbNumberInputDialog.clearKey));
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(LcbNumberInputDialog.textFieldKey),
    );
    expect(field.controller!.text, isEmpty);
    // 清空后清除叉自己隐藏。
    expect(find.byKey(LcbNumberInputDialog.clearKey), findsNothing);

    await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
    await tester.pumpAndSettle();
    expect(result, 0);
  });

  testWidgets('输入框为空时不显示清除叉，键入内容后出现', (tester) async {
    await _open(tester, show: _skipDurationShow());

    expect(find.byKey(LcbNumberInputDialog.clearKey), findsNothing);
    final input = find.byKey(LcbNumberInputDialog.textFieldKey);
    await tester.enterText(input, '12');
    await tester.pump();
    expect(find.byKey(LcbNumberInputDialog.clearKey), findsOneWidget);

    await tester.tap(find.byKey(LcbNumberInputDialog.clearKey));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(find.byKey(LcbNumberInputDialog.clearKey), findsNothing);
  });

  testWidgets('maxLength 限制数字位数，负号不计入', (tester) async {
    await _open(
      tester,
      show: (ctx) => showLcbNumberInputDialog(
        context: ctx,
        title: '数值',
        hint: '请输入',
        initialValue: null,
        min: -99,
        max: 999,
        maxLength: 3,
      ),
    );
    final input = find.byKey(LcbNumberInputDialog.textFieldKey);
    final controller = tester.widget<TextField>(input).controller!;

    await tester.enterText(input, '12345');
    await tester.pump();
    expect(controller.text, '123');

    await tester.enterText(input, '-1234');
    await tester.pump();
    expect(controller.text, '-123');
  });

  testWidgets('键入数值后按键盘完成键直接提交', (tester) async {
    int? result;
    await _open(
      tester,
      show: (ctx) async => result = await showLcbNumberInputDialog(
        context: ctx,
        title: '片头时长',
        hint: '每集开头跳过多少秒',
        initialValue: null,
      ),
    );

    final input = find.byKey(LcbNumberInputDialog.textFieldKey);
    await tester.showKeyboard(input);
    await tester.enterText(input, '45');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 45);
  });

  testWidgets('超过上限钳制为 max，低于下限与非法输入按规则处理', (tester) async {
    Future<int?> submit(
      String text, {
      int? initialValue = 0,
      int min = 0,
      int? max = 900,
      int emptyValue = 0,
    }) async {
      int? result;
      await _open(
        tester,
        show: (ctx) async => result = await showLcbNumberInputDialog(
          context: ctx,
          title: '数值',
          hint: '请输入',
          initialValue: initialValue,
          min: min,
          max: max,
          emptyValue: emptyValue,
        ),
      );
      await tester.enterText(
        find.byKey(LcbNumberInputDialog.textFieldKey),
        text,
      );
      await tester.tap(find.byKey(LcbNumberInputDialog.confirmKey));
      await tester.pumpAndSettle();
      return result;
    }

    expect(await submit('1200'), 900);
    expect(await submit('abc'), 0);
    expect(await submit('90'), 90);

    // 自定义范围与空值：空按 emptyValue，再被 min/max 钳制。
    expect(
      await submit('', initialValue: null, min: 1, max: 10, emptyValue: 3),
      3,
    );
    expect(
      await submit('0', initialValue: null, min: 1, max: 10, emptyValue: 3),
      1,
    );
    expect(
      await submit('99', initialValue: null, min: 1, max: 10, emptyValue: 3),
      10,
    );
    // min < 0 时允许开头负号，低于下限仍按 min 钳制。
    expect(
      await submit('-30', initialValue: null, min: -10, max: 10, emptyValue: 3),
      -10,
    );
  });

  testWidgets('只接受整数：中文、字母、符号与全角数字被过滤', (tester) async {
    await _open(tester, show: _skipDurationShow(initialValue: 30));
    final input = find.byKey(LcbNumberInputDialog.textFieldKey);
    final controller = tester.widget<TextField>(input).controller!;

    await tester.enterText(input, '中文12a3-4５６');
    await tester.pump();
    expect(controller.text, '1234');

    // min >= 0 时负号也不接受；中间多出的负号同样丢弃。
    await tester.enterText(input, '-30');
    await tester.pump();
    expect(controller.text, '30');

    await tester.enterText(input, '1-2');
    await tester.pump();
    expect(controller.text, '12');
  });

  testWidgets('点关闭按钮取消不返回结果', (tester) async {
    int? result;
    var completed = false;
    await _open(
      tester,
      show: (ctx) async {
        result = await showLcbNumberInputDialog(
          context: ctx,
          title: '片头时长',
          hint: '每集开头跳过多少秒',
          initialValue: 90,
        );
        completed = true;
        return result;
      },
    );

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(result, isNull);
  });

  testWidgets('后缀/说明/预设/清除均可省略，确认文案可定制', (tester) async {
    await _open(
      tester,
      show: (ctx) => showLcbNumberInputDialog(
        context: ctx,
        title: '数值',
        hint: '请输入',
        initialValue: 1,
        confirmLabel: '确定',
      ),
    );

    expect(find.byKey(LcbNumberInputDialog.fieldKey), findsOneWidget);
    expect(find.text('秒'), findsNothing);
    expect(find.byKey(LcbNumberInputDialog.presetKey(0)), findsNothing);
    expect(find.byKey(LcbNumberInputDialog.clearKey), findsNothing);
    expect(find.text('确定'), findsOneWidget);
    expect(find.text('保存'), findsNothing);
  });

  testWidgets('深色模式下输入行与文字走弹框语义色', (tester) async {
    LcbColors.applyTheme(themeMode: 'dark');
    // 弹框色值在 build 时读取 LcbColors，不能 const 化。
    // ignore: prefer_const_constructors
    // ignore: prefer_const_constructors
    await tester.pumpWidget(
      // ignore: prefer_const_constructors
      MaterialApp(
        // ignore: prefer_const_constructors
        home: Scaffold(
          // ignore: prefer_const_constructors
          body: LcbNumberInputDialog(
            title: '片头时长',
            hint: '每集开头跳过多少秒',
            initialValue: 30,
            suffix: '秒',
            showClear: true,
          ),
        ),
      ),
    );

    final field = tester.widget<Container>(
      find.byKey(LcbNumberInputDialog.fieldKey),
    );
    expect((field.decoration! as BoxDecoration).color, darkPalette.dialogField);
    final input = tester.widget<TextField>(
      find.byKey(LcbNumberInputDialog.textFieldKey),
    );
    expect(input.style!.color, darkPalette.dialogTitle);
    expect(input.decoration!.hintStyle!.color, darkPalette.sidebarLabel);
    // 清除按钮沿用搜索栏的固定配色，深色模式下同样是 #BFBFC2 圆底白叉。
    final clearCircle =
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.byKey(LcbNumberInputDialog.clearKey),
                    matching: find.byType(Container),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(clearCircle.color, const Color(0xFFBFBFC2));
    final clearIcon = tester.widget<Icon>(find.byIcon(CupertinoIcons.xmark));
    expect(clearIcon.size, 10);
    expect(clearIcon.color, Colors.white);
  });
}
