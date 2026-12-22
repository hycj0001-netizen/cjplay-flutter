import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/pages/player_page.dart';
import 'package:lai_cui_ba/ui/widgets/player_bar.dart';

/// window_manager 在 Android 没有 MethodChannel 实现，播放页任何一次调用
/// 都会抛 MissingPluginException。这组测试钉住「Android 分支不碰窗口接口」：
/// 全屏改走 SystemChrome、画中画这类桌面按钮直接不摆，而不是点了没反应。

Future<void> _wide(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    backgroundColor: Colors.black,
    body: Align(alignment: Alignment.bottomCenter, child: child),
  ),
);

PlayerBar _bar({VoidCallback? onMiniWindow}) => PlayerBar(
  playing: true,
  position: const Duration(minutes: 2, seconds: 25),
  duration: const Duration(minutes: 49),
  rate: 1.0,
  visible: true,
  onTogglePlay: () {},
  onSeekStart: () {},
  onSeekEnd: () {},
  onSeekChanged: (_) {},
  onSubtitle: () {},
  subtitleOpen: false,
  onDanmaku: () {},
  danmakuOn: false,
  danmakuAsking: false,
  onAspect: () {},
  aspectOpen: false,
  onPicture: () {},
  pictureOpen: false,
  onInfo: () {},
  infoOpen: false,
  onEpisodes: () {},
  episodesOpen: false,
  episodeCount: 3,
  onSkipPanel: () {},
  iconMode: true,
  volume: 80,
  onFullScreen: () {},
  onMiniWindow: onMiniWindow,
);

void main() {
  test('全屏分派：桌面只调窗口接口，Android 只调系统栏接口', () async {
    var desktopCalls = 0;
    var androidCalls = 0;
    bool? desktopNext;
    bool? androidNext;

    await dispatchFullScreen(
      desktop: true,
      next: true,
      onDesktop: (v) async {
        desktopCalls++;
        desktopNext = v;
      },
      onAndroid: (v) async {
        androidCalls++;
        androidNext = v;
      },
    );
    expect(desktopCalls, 1);
    expect(androidCalls, 0);
    expect(desktopNext, isTrue);

    await dispatchFullScreen(
      desktop: false,
      next: false,
      onDesktop: (v) async => desktopCalls++,
      onAndroid: (v) async {
        androidCalls++;
        androidNext = v;
      },
    );
    // Android 分支绝不碰 windowManager，也不累计桌面调用。
    expect(desktopCalls, 1);
    expect(androidCalls, 1);
    expect(androidNext, isFalse);
  });

  test('全屏旋转：Android 锁横屏/还原竖屏，桌面一次都不调', () async {
    final applied = <List<DeviceOrientation>>[];

    await applyPlayerOrientation(
      desktop: false,
      fullScreen: true,
      apply: (value) async => applied.add(value),
    );
    await applyPlayerOrientation(
      desktop: false,
      fullScreen: false,
      apply: (value) async => applied.add(value),
    );
    await applyPlayerOrientation(
      desktop: true,
      fullScreen: true,
      apply: (value) async => applied.add(value),
    );

    expect(applied, [
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
      [DeviceOrientation.portraitUp],
    ], reason: '桌面不能跟着播放页转屏');
  });

  test('Esc 先收面板再关播放页', () {
    expect(
      playerEscapeTarget(panelOpen: true),
      PlayerEscapeTarget.panel,
      reason: '面板开着时 Esc 只收面板',
    );
    expect(
      playerEscapeTarget(panelOpen: false),
      PlayerEscapeTarget.player,
      reason: '没有面板时 Esc 关闭播放页',
    );
  });

  testWidgets('底栏画中画按钮：桌面回调在时显示，Android 传 null 则不摆',
      (tester) async {
    await _wide(tester);

    await tester.pumpWidget(_wrap(_bar(onMiniWindow: () {})));
    expect(find.byKey(const ValueKey('player-mini-window')), findsOneWidget);

    await tester.pumpWidget(_wrap(_bar(onMiniWindow: null)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-mini-window')), findsNothing);
  });
}
