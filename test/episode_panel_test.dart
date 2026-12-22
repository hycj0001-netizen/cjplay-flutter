import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/track_choice.dart';
import 'package:lai_cui_ba/ui/widgets/episode_panel.dart';
import 'package:lai_cui_ba/ui/widgets/track_panel.dart';

Future<void> _wide(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1040);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('列出每一集，标题写着总集数', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: [for (var i = 1; i <= 12; i++) '第$i集'],
          currentIndex: 0,
          onPick: (_) {},
        ),
      ),
    );

    expect(find.text('选集'), findsOneWidget);
    expect(find.text('共 12 集'), findsOneWidget);
    expect(find.text('第1集'), findsOneWidget);
    expect(find.text('第12集'), findsOneWidget);
  });

  testWidgets('点哪一集就报哪一个下标，点正在播的那集不发生任何事', (tester) async {
    await _wide(tester);
    final picked = <int>[];
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: [for (var i = 1; i <= 6; i++) '第$i集'],
          currentIndex: 2,
          onPick: picked.add,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('episode-chip-2')));
    await tester.pump();
    expect(picked, isEmpty);

    await tester.tap(find.byKey(const ValueKey('episode-chip-4')));
    await tester.pump();
    expect(picked, [4]);
  });

  testWidgets('没有集号的作品用下标兜底，长名字省略中间保留首尾', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: const ['', '第十二集：一个特别特别长的标题'],
          currentIndex: -1,
          onPick: (_) {},
        ),
      ),
    );

    expect(find.text('1'), findsOneWidget);
    // 超过 14 字时省略中间：保留开头「第十二集：一个」和结尾「特别长的标题」，
    // 比只砍尾部更能认出是哪一集，也不会顶破 64 宽的格子。
    expect(find.text('第十二集：一个…特别长的标题'), findsOneWidget);
  });

  testWidgets('选集抽屉能搜索并能倒序', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: [for (var i = 1; i <= 12; i++) '第$i集'],
          currentIndex: 0,
          onPick: (_) {},
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第3');
    await tester.pumpAndSettle();
    expect(find.text('第3集'), findsOneWidget);
    expect(find.text('第4集'), findsNothing);

    await tester.tap(find.text('正序'));
    await tester.pumpAndSettle();
    expect(find.text('倒序'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('第12集'), findsOneWidget);
  });

  testWidgets('切换线路平时收起，点顶栏同款按钮展开在剧集上方', (tester) async {
    await _wide(tester);
    final picked = <int>[];
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: const ['第1集', '第2集', '第3集'],
          currentIndex: 0,
          onPick: (_) {},
          tracks: TrackSections(
            choices: const TrackChoices(),
            lines: const ['线路一', '线路二'],
            lineIndex: 0,
            onLine: picked.add,
          ),
        ),
      ),
    );

    // 默认收起：不占选集列表的位置，只有顶栏按钮。
    expect(find.byKey(const ValueKey('episode-tracks-toggle')), findsOneWidget);
    expect(find.text('切换线路'), findsOneWidget);
    expect(find.text('线路'), findsNothing);
    expect(find.text('线路一'), findsNothing);
    // 选集原有的标题、集数仍在。
    expect(find.text('选集'), findsOneWidget);
    expect(find.text('共 3 集'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('episode-tracks-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('收起线路'), findsOneWidget);
    expect(find.text('线路'), findsOneWidget);
    expect(find.text('线路一'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('线路一')).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('episode-chip-0'))).dy),
      reason: '展开后线路要在剧集列表上方',
    );

    await tester.tap(find.text('线路二'));
    await tester.pump();
    expect(picked, [1]);

    // 再点一次收回去。
    await tester.tap(find.byKey(const ValueKey('episode-tracks-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('线路一'), findsNothing);
    expect(find.byKey(const ValueKey('episode-chip-0')), findsOneWidget);
  });

  testWidgets('切线路重开时线路区已经展开，不用再点一次', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: const ['第1集', '第2集'],
          currentIndex: 1,
          onPick: (_) {},
          initialTracksExpanded: true,
          tracks: TrackSections(
            choices: const TrackChoices(),
            lines: const ['线路一', '线路二'],
            lineIndex: 1,
            onLine: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('收起线路'), findsOneWidget);
    expect(find.text('线路'), findsOneWidget);
    expect(find.text('线路一'), findsOneWidget);
    expect(find.text('线路二'), findsOneWidget);
    // 剧集列表还在，新线路的选中状态由调用方传入。
    expect(find.byKey(const ValueKey('episode-chip-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('episode-tracks-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('线路一'), findsNothing);
    expect(find.text('切换线路'), findsOneWidget);
  });

  testWidgets('搜索剧集时收线路区，关掉搜索再回来', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: const ['第1集', '第2集'],
          currentIndex: 0,
          onPick: (_) {},
          tracks: TrackSections(
            choices: const TrackChoices(),
            lines: const ['线路一', '线路二'],
            lineIndex: 0,
            onLine: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('episode-tracks-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('线路一'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(find.text('线路'), findsNothing, reason: '搜索时别跟剧集结果抢位置');
    expect(find.text('线路一'), findsNothing);
    expect(
      find.byKey(const ValueKey('episode-tracks-toggle')),
      findsNothing,
      reason: '搜索时顶栏不摆线路开关',
    );

    await tester.tap(find.byIcon(Icons.search_off));
    await tester.pumpAndSettle();
    expect(find.text('线路一'), findsOneWidget, reason: '关掉搜索回到展开状态');
  });

  testWidgets('没有剧集只有线路时，抽屉标题改为切换线路', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: const [],
          currentIndex: -1,
          onPick: (_) {},
          tracks: TrackSections(
            choices: const TrackChoices(),
            lines: const ['线路一', '线路二'],
            lineIndex: 0,
            onLine: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('切换线路'), findsOneWidget);
    expect(find.text('线路一'), findsOneWidget);
    expect(find.text('共 0 集'), findsNothing);
    expect(find.byIcon(Icons.search), findsNothing);
    expect(find.text('没有匹配的剧集'), findsNothing);
    expect(
      find.byKey(const ValueKey('episode-tracks-toggle')),
      findsNothing,
      reason: '没有剧集时整个抽屉就是来选线路的，不用再点开',
    );
  });

  testWidgets('没有可切内容时不摆线路组', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      _wrap(
        EpisodePanel(
          episodes: const ['第1集', '第2集'],
          currentIndex: 0,
          onPick: (_) {},
        ),
      ),
    );

    expect(find.text('线路'), findsNothing);
    expect(find.text('切换线路'), findsNothing);
    expect(find.text('选集'), findsOneWidget);
  });
}
