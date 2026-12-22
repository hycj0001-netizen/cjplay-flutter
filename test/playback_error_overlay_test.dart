import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/playback_error_overlay.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 1280, height: 720, child: child)),
);

void main() {
  testWidgets('打不开时只摆人话和重试，不把播放地址显示给观众', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var retried = 0;
    await tester.pumpWidget(
      _wrap(
        PlaybackErrorOverlay(
          raw: 'mpv: Could not create window',
          onRetry: () => retried++,
        ),
      ),
    );

    expect(find.text('这一集打不开'), findsOneWidget);
    // 一句能动手的人话；mpv 原文（含地址）不摆给观众。
    expect(
      find.text('无法创建播放画面：这台机器（或远程桌面）不支持当前的渲染方式'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('playback-error-raw')), findsNothing);
    expect(find.textContaining('mpv:'), findsNothing);
    // 没有别的线路、也没有可用猫源时，不摆按不动的按钮，也不再摆「下一集」。
    expect(find.text('切换线路'), findsNothing);
    expect(find.text('猫源配置网页'), findsNothing);
    expect(find.text('下一集'), findsNothing);

    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(retried, 1);
  });

  testWidgets('直播失败用原版话术，和影视分开', (tester) async {
    await tester.pumpWidget(
      _wrap(
        PlaybackErrorOverlay(
          raw: 'Failed to open http://127.0.0.1:44675/hls?u=secret&key=abc',
          isLive: true,
          onRetry: () {},
        ),
      ),
    );

    expect(find.text('这个台的线路都打不开'), findsOneWidget);
    expect(find.text('多半是线路失效了，换个台试试'), findsOneWidget);
    expect(find.text('这一集打不开'), findsNothing);
    // 地址既不显示在人话里，也不作为原文行显示。
    expect(find.textContaining('http://'), findsNothing);
    expect(find.textContaining('secret'), findsNothing);
  });

  testWidgets('未分类的 mpv 错误也不回显带地址的原文', (tester) async {
    // 这句不命中任何已知分类，走兜底；里面塞一段带签名的播放地址。
    const raw = 'mpv: stream aborted http://127.0.0.1:44675/hls?key=xyz';
    await tester.pumpWidget(
      _wrap(
        PlaybackErrorOverlay(raw: raw, onRetry: () {}),
      ),
    );

    expect(find.textContaining('http://'), findsNothing);
    expect(find.textContaining('key=xyz'), findsNothing);
    expect(
      find.text('这一集暂时打不开，源可能换了地址或格式不支持'),
      findsOneWidget,
    );
    // 影视仍给一句人话，不是空白。
    expect(find.text('这一集打不开'), findsOneWidget);
  });

  testWidgets('重试中按钮不重复触发，有别的线路时给切换出口', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var retried = 0;
    var switched = 0;
    await tester.pumpWidget(
      _wrap(
        PlaybackErrorOverlay(
          raw: '404 Not Found',
          retrying: true,
          onRetry: () => retried++,
          onSwitchLine: () => switched++,
        ),
      ),
    );

    expect(find.text('正在重试…'), findsOneWidget);
    await tester.tap(find.text('正在重试…'));
    await tester.pump();
    expect(retried, 0);

    expect(find.text('下一集'), findsNothing);
    await tester.tap(find.text('切换线路'));
    await tester.pump();
    expect(switched, 1);
  });

  testWidgets('有可用猫源时，失败态给一个能点的配置网页按钮', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var opened = 0;
    await tester.pumpWidget(
      _wrap(
        PlaybackErrorOverlay(
          raw: '403 Forbidden',
          onRetry: () {},
          onOpenCatPanel: () => opened++,
        ),
      ),
    );

    expect(find.byKey(const ValueKey('playback-cat-panel')), findsOneWidget);
    await tester.tap(find.text('猫源配置网页'));
    await tester.pump();
    expect(opened, 1);
  });
}
