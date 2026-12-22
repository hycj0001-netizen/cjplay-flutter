import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/player_button_layout.dart';
import 'package:lai_cui_ba/ui/pages/player_page.dart';

/// 「播放页按钮样式」（player_buttons）必须覆盖顶栏操作按钮，不能只管底栏。
/// 图标模式保持原版截图：MPV 文字 + 闪电 / |< / >> / >| / 评论 / 诊断图标；
/// 文字模式把这些按钮换成短标签，竖屏只剩「跳过片头片尾」也照样是文字。
Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(backgroundColor: Colors.black, body: child),
);

Future<void> _wide(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

PlayerTopBar _topBar({
  bool iconMode = false,
  bool hardware = true,
  VoidCallback? onKernel,
  VoidCallback? onToggleHardware,
  VoidCallback? onIntro,
  VoidCallback? onSkipSettings,
  VoidCallback? onOutro,
  VoidCallback? onComments,
  VoidCallback? onDiagnose,
  PlayerButtonLayout? layout,
}) => PlayerTopBar(
  title: '示例影片',
  subtitle: '第1集 · 共30集',
  onClose: () {},
  visible: true,
  onKernel: onKernel ?? () {},
  hardware: hardware,
  onToggleHardware: onToggleHardware ?? () {},
  onIntro: onIntro ?? () {},
  onSkipSettings: onSkipSettings ?? () {},
  onOutro: onOutro ?? () {},
  onComments: onComments ?? () {},
  onDiagnose: onDiagnose ?? () {},
  maximized: false,
  windowing: false,
  iconMode: iconMode,
  layout: layout ?? PlayerButtonLayout.defaults,
);

void main() {
  const labels = ['硬解', '片头', '跳过片头片尾', '片尾', '评论', 'AI 诊断'];
  const icons = [
    Icons.bolt,
    Icons.skip_previous,
    Icons.fast_forward,
    Icons.skip_next,
    Icons.chat_bubble,
    Icons.medical_information,
  ];

  testWidgets('电脑端图标模式：原版 MPV 文字 + 一排图标', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_topBar(iconMode: true)));

    expect(find.text('MPV'), findsOneWidget);
    for (final icon in icons) {
      expect(find.byIcon(icon), findsOneWidget, reason: '缺了图标 $icon');
    }
    for (final label in labels) {
      expect(find.text(label), findsNothing, reason: '图标模式不该再写「$label」');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏按钮默认顺序不随样式切换改变', (tester) async {
    await _wide(tester);
    const order = [
      'player-kernel',
      'player-hardware',
      'player-intro',
      'player-skip',
      'player-outro',
      'player-comments',
      'player-diagnose',
    ];
    for (final iconMode in [true, false]) {
      await tester.pumpWidget(_wrap(_topBar(iconMode: iconMode)));
      var lastLeft = double.negativeInfinity;
      for (final key in order) {
        final left = tester.getRect(find.byKey(ValueKey(key))).left;
        expect(left, greaterThan(lastLeft), reason: '$key 顺序被改动了');
        lastLeft = left;
      }
    }
  });

  testWidgets('电脑端文字模式：顶栏操作按钮切换为短标签且可点击', (tester) async {
    await _wide(tester);
    var hardware = 0;
    var intro = 0;
    var skip = 0;
    var outro = 0;
    var comments = 0;
    var diagnose = 0;
    await tester.pumpWidget(
      _wrap(
        _topBar(
          onToggleHardware: () => hardware++,
          onIntro: () => intro++,
          onSkipSettings: () => skip++,
          onOutro: () => outro++,
          onComments: () => comments++,
          onDiagnose: () => diagnose++,
        ),
      ),
    );

    expect(find.text('MPV'), findsOneWidget);
    for (final label in labels) {
      expect(find.text(label), findsOneWidget, reason: '缺了「$label」');
    }
    for (final icon in icons) {
      expect(find.byIcon(icon), findsNothing, reason: '文字模式不该画图标 $icon');
    }

    await tester.tap(find.byKey(const ValueKey('player-hardware')));
    await tester.tap(find.byKey(const ValueKey('player-intro')));
    await tester.tap(find.byKey(const ValueKey('player-skip')));
    await tester.tap(find.byKey(const ValueKey('player-outro')));
    await tester.tap(find.byKey(const ValueKey('player-comments')));
    await tester.tap(find.byKey(const ValueKey('player-diagnose')));
    expect(
      [hardware, intro, skip, outro, comments, diagnose],
      [1, 1, 1, 1, 1, 1],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('软解状态在文字模式显示「软解」', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(_wrap(_topBar(hardware: false)));

    expect(find.text('软解'), findsOneWidget);
    expect(find.text('硬解'), findsNothing);
    expect(find.byIcon(Icons.offline_bolt), findsNothing);
  });

  testWidgets('手机竖屏文字模式：只留「跳过片头片尾」文字且不溢出', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(_wrap(_topBar()));

    expect(find.byKey(const ValueKey('player-skip')), findsOneWidget);
    expect(find.text('跳过片头片尾'), findsOneWidget);
    expect(find.byIcon(Icons.fast_forward), findsNothing);
    expect(find.byKey(const ValueKey('player-hardware')), findsNothing);
    expect(find.byKey(const ValueKey('player-comments')), findsNothing);
    expect(find.text('示例影片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机竖屏图标模式：只留自动跳过图标', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(_wrap(_topBar(iconMode: true)));

    expect(find.byKey(const ValueKey('player-skip')), findsOneWidget);
    expect(find.byIcon(Icons.fast_forward), findsOneWidget);
    expect(find.text('跳过片头片尾'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏跟随按钮布局：重排顺序、隐藏按钮生效，竖屏规则仍保留', (tester) async {
    await _wide(tester);
    final layout = PlayerButtonLayout.normalized(
      top: const ['comments', 'kernel', 'decoder'],
      bottom: const [
        'rate',
        'subtitle',
        'aspect',
        'picture',
        'info',
        'cast',
        'episodes',
        'mini',
        'fullscreen',
      ],
      hidden: const ['intro', 'skip', 'outro', 'diagnose'],
    );
    await tester.pumpWidget(
      _wrap(_topBar(iconMode: false, layout: layout)),
    );

    double leftOf(String key) =>
        tester.getRect(find.byKey(ValueKey(key))).left;
    expect(leftOf('player-comments'), lessThan(leftOf('player-kernel')));
    expect(leftOf('player-kernel'), lessThan(leftOf('player-hardware')));
    for (final key in [
      'player-intro',
      'player-skip',
      'player-outro',
      'player-diagnose',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: '$key 已隐藏');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机竖屏的跳过按钮隐藏后不再硬塞其他顶栏按钮', (tester) async {
    await _phone(tester);
    final layout = PlayerButtonLayout.normalized(
      top: const ['kernel', 'decoder', 'intro', 'outro', 'comments', 'diagnose'],
      bottom: const [
        'rate',
        'subtitle',
        'aspect',
        'picture',
        'info',
        'cast',
        'episodes',
        'mini',
        'fullscreen',
      ],
      hidden: const ['skip'],
    );
    await tester.pumpWidget(_wrap(_topBar(iconMode: true, layout: layout)));

    expect(find.byKey(const ValueKey('player-skip')), findsNothing);
    expect(find.byKey(const ValueKey('player-kernel')), findsNothing);
    expect(find.byKey(const ValueKey('player-hardware')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
