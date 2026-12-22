import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/short_drama_follow.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/detail_action_dialogs.dart';
import 'package:lai_cui_ba/ui/widgets/follow_calendar_dialog.dart';

MediaItem _item() => const MediaItem(
      id: 'vod-7',
      title: '短剧七',
      siteKey: 'site-a',
      episodes: ['第1集', '第2集', '第3集'],
      latest: '更新至第3集',
    );

Future<void> _open(WidgetTester tester, AppStore store) async {
  await tester.binding.setSurfaceSize(const Size(800, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StoreScope(
          store: store,
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showFollowDialog(
                context,
                '短剧七',
                store: store,
                item: _item(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('详情页点追更弹日历 sheet，加入后写进本机快照', (tester) async {
    final store = await AppStore.load();
    await _open(tester, store);
    // 1.1.9 主入口是日历 sheet，不是「短剧/平台」二选一弹框。
    expect(find.byKey(shortDramaFollowSheetKey), findsOneWidget);
    expect(find.byKey(shortDramaFollowJoinKey), findsOneWidget);

    await tester.tap(find.byKey(shortDramaFollowJoinKey));
    await tester.pumpAndSettle();
    expect(store.shortDramaFollows, hasLength(1));
    expect(store.shortDramaFollows.single.episode, 3);
    expect(find.text('已加入追更'), findsOneWidget);
  });

  testWidgets('已加入时日历 sheet 显示已加入，再点取消后从列表移除', (tester) async {
    final store = await AppStore.load();
    await store.addShortDramaFollow(ShortDramaFollow.fromMedia(
      _item(),
      nowMs: 1,
    ));
    await _open(tester, store);
    expect(find.text('已加入追更'), findsOneWidget);

    await tester.tap(find.byKey(shortDramaFollowJoinKey));
    await tester.pumpAndSettle();
    expect(store.shortDramaFollows, isEmpty);
    expect(find.text('加入追更'), findsOneWidget);
  });
}
