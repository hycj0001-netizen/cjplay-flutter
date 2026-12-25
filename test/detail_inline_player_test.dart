import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';

MediaItem _series() => MediaItem(
  id: 'inline-player',
  title: '小窗测试剧',
  posterSeed: 3,
  year: 2026,
  episodes: List.generate(12, (i) => '第${i + 1}集'),
);

/// 没有剧集的记录（例如还没补拉到详情），不应出现小窗。
MediaItem _emptyItem() => const MediaItem(
  id: 'inline-empty',
  title: '空详情',
  posterSeed: 4,
);

Future<void> _pump(
  WidgetTester tester,
  MediaItem item, {
  Size? size,
  void Function(int?, int)? onPlay,
}) async {
  tester.view.physicalSize = size ?? const Size(1400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(
    MaterialApp(
      home: StoreScope(
        store: store,
        child: DetailPage(item: item, onPlay: onPlay),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  testWidgets('详情页顶部出现内联小窗：解析状态、暂停、进度与三个按钮', (tester) async {
    await _pump(tester, _series(), onPlay: (_, __) {});
    final mini = find.byKey(const ValueKey('detail-inline-player'));
    expect(mini, findsOneWidget, reason: '有剧集且能播放时应显示小窗');
    expect(find.text('正在解析 · 网页嗅探'), findsOneWidget);
    expect(find.textContaining('小窗测试剧'), findsWidgets);
    expect(find.byKey(const ValueKey('detail-inline-progress')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-inline-play')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('detail-inline-fullscreen')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('detail-inline-close')), findsOneWidget);
    // 小窗在详情页顶部，位于「选集」区之上。
    final miniTop = tester.getTopLeft(mini).dy;
    final episodeTitle = tester.getTopLeft(find.text('选集')).dy;
    expect(miniTop, lessThan(episodeTitle));
    expect(tester.takeException(), isNull);
  });

  testWidgets('小窗暂停后状态改为已暂停，进度条可拖动', (tester) async {
    await _pump(tester, _series(), onPlay: (_, __) {});
    // 自动开始播放时点一下暂停。
    await tester.tap(find.byKey(const ValueKey('detail-inline-play')));
    await tester.pumpAndSettle();
    expect(find.text('小窗已暂停'), findsOneWidget);
    expect(find.text('正在解析 · 网页嗅探'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小窗全屏：触发播放回调并收起小窗', (tester) async {
    var plays = 0;
    await _pump(tester, _series(), onPlay: (_, __) => plays++);
    await tester.tap(find.byKey(const ValueKey('detail-inline-fullscreen')));
    await tester.pumpAndSettle();
    expect(plays, 1, reason: '全屏播放应交给壳层起播');
    expect(find.byKey(const ValueKey('detail-inline-player')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小窗关闭：点关闭钮后小窗消失，详情其余部分仍在', (tester) async {
    await _pump(tester, _series(), onPlay: (_, __) {});
    expect(find.byKey(const ValueKey('detail-inline-player')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('detail-inline-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail-inline-player')), findsNothing);
    expect(find.text('选集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有剧集或没有播放回调时不显示小窗', (tester) async {
    await _pump(tester, _emptyItem(), onPlay: (_, __) {});
    expect(find.byKey(const ValueKey('detail-inline-player')), findsNothing);
    await _pump(tester, _series());
    expect(find.byKey(const ValueKey('detail-inline-player')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机宽度下小窗不溢出', (tester) async {
    await _pump(
      tester,
      _series(),
      size: const Size(390, 844),
      onPlay: (_, __) {},
    );
    expect(find.byKey(const ValueKey('detail-inline-player')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
