import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/nav.dart' show lcbFollowCalendarRefresh;
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.putHistory(
    HistoryEntry(
      key: 'src|site|1',
      sourceId: 'src',
      title: '网格测试片',
      poster: '',
      episode: '第40集',
      episodeIndex: 39,
      positionMs: 1000,
      durationMs: 10000,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      siteKey: 'site',
      vodId: '1',
    ),
  );
  await store.toggleFavorite(
    const FavoriteEntry(
      key: 'src|site|9',
      sourceId: 'src',
      title: '收藏测试片',
      poster: '',
      siteKey: 'site',
      vodId: '9',
      latest: '共 2 集',
    ),
  );
  return store;
}

Future<void> _openMine(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(1344, 850);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('我的').first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('侧栏四项，我的页按 1.1.9 摆历史/收藏/追剧三标签', (tester) async {
    final store = await _store();
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    for (final label in ['首页', '资源', '我的', '设置']) {
      expect(find.text(label), findsWidgets, reason: '侧栏缺少 $label');
    }
    for (final label in ['收藏', '历史']) {
      expect(find.text(label), findsNothing, reason: '$label 不该再单独占侧栏');
    }

    await tester.tap(find.text('我的').first);
    await tester.pumpAndSettle();

    expect(store.mineTab, 0);
    for (final label in ['历史', '收藏', '追剧']) {
      expect(find.text(label), findsOneWidget, reason: '我的页缺少 $label 标签');
    }
    expect(find.text('网格测试片'), findsOneWidget);
  });

  testWidgets('我的页头 tab 顺序跟随「我的界面」设置（追剧排最前）', (tester) async {
    final store = await _store();
    await store.reorderMineTab(2, 0); // 追剧 / 历史 / 收藏

    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.text('我的').first);
    await tester.pumpAndSettle();

    // 三个标签的横向位置应重排：追剧最靠左、收藏最靠右。
    final followX = tester.getTopLeft(find.text('追剧')).dx;
    final historyX = tester.getTopLeft(find.text('历史')).dx;
    final favX = tester.getTopLeft(find.text('收藏')).dx;
    expect(followX, lessThan(historyX));
    expect(historyX, lessThan(favX));
  });

  testWidgets('历史网格按钮切真实网格：固定窄卡 + 列表图标', (tester) async {
    final store = await _store();
    await _openMine(tester, store);

    expect(find.text('第40集'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('history-grid-button')));
    await tester.pumpAndSettle();

    expect(store.historyGrid, isTrue);
    expect(find.text('网格测试片'), findsOneWidget);
    expect(find.text('第40集'), findsOneWidget);
    // 原版历史网格是固定 121px 海报，宽窗口只加列数。
    expect(
      find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 121.0 && w.height == 181.5,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is Icon && w.icon == CupertinoIcons.list_bullet,
      ),
      findsOneWidget,
      reason: '网格态页头应显示列表图标',
    );

    await tester.tap(find.byKey(const ValueKey('history-grid-button')));
    await tester.pumpAndSettle();
    expect(store.historyGrid, isFalse);
    expect(
      find.byWidgetPredicate(
        (w) => w is Icon && w.icon == CupertinoIcons.square_grid_2x2,
      ),
      findsOneWidget,
      reason: '列表态页头应显示网格图标',
    );
  });

  testWidgets('收藏/追剧标签接真实内容，追剧刷新只发真实信号', (tester) async {
    final store = await _store();
    await _openMine(tester, store);

    await tester.tap(find.text('收藏').last);
    await tester.pumpAndSettle();
    expect(store.mineTab, 1);
    expect(find.text('收藏测试片'), findsOneWidget);
    expect(find.text('网格测试片'), findsNothing);

    await tester.tap(find.text('追剧').last);
    await tester.pumpAndSettle();
    expect(store.mineTab, 2);
    expect(find.text('还没有登录 Trakt 或 Bangumi'), findsOneWidget);
    expect(find.byKey(const ValueKey('follow-refresh-button')), findsOneWidget);

    final before = lcbFollowCalendarRefresh.value;
    await tester.tap(find.byKey(const ValueKey('follow-refresh-button')));
    await tester.pumpAndSettle();
    expect(lcbFollowCalendarRefresh.value, before + 1);
  });
}
