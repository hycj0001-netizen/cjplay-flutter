import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart'
    show MaterialApp, Scaffold, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/detail_nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/common_pages.dart';
import 'package:lai_cui_ba/ui/pages/home_page.dart';
import 'package:lai_cui_ba/ui/shell.dart';

/// 「接着看」这条路：卡片上写着第39集，点进去就得是第39集。
///
/// 三处以前各说各话：继续观看卡片的 id 是 `源|站点|vodId` 这种复合串（拿它
/// 去问详情必然空手而归），点进去落在第1集；历史行右边的圆钮 onTap 是空的；
/// 首页大图的播放一律从第1集开始，哪怕历史里记着第39集。
void main() {
  setUpAll(() {
    AppStore.seedSampleUserData = true;
    AppStore.seedSampleSource = true;
  });

  Future<AppStore> seededStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  testWidgets('继续观看卡片打开它记着的那一集', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await seededStore();
    MediaItem? opened;
    int? openedAt;

    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: LcbDetailScope(
            open: (item, {int? episodeIndex}) {
              opened = item;
              openedAt = episodeIndex;
            },
            child: const HomePage(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('继续观看'), findsOneWidget);
    await tester.tap(find.text('尚公主').first);
    await tester.pump();

    // 第39集是示例历史的记录（episodeIndex 38）。
    expect(openedAt, 38);
    // 详情页拿到的必须是源自己的 vod id，不能是 history 的复合 key。
    expect(opened?.id, '575857');
    expect(opened?.siteKey, 'nodejs_jianpian');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('历史行右边的圆钮打开详情，并停在这一集', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await seededStore();
    MediaItem? opened;
    int? openedAt;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreScope(
            store: store,
            child: LcbDetailScope(
              open: (item, {int? episodeIndex}) {
                opened = item;
                openedAt = episodeIndex;
              },
              child: const HistoryPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 原版历史行的圆钮是进入详情，不是直接播；详情里再由「继续」开播。
    await tester.tap(find.byIcon(CupertinoIcons.play_fill).first);
    await tester.pump();

    expect(openedAt, 38);
    expect(opened?.id, '575857');
    expect(opened?.siteKey, 'nodejs_jianpian');
  });

  group('AppStore.startEpisodeFor', () {
    test('有历史就回到历史那一集，没有历史从第1集开始', () async {
      final store = await seededStore();
      const series = MediaItem(
        id: '575857',
        title: '尚公主',
        siteKey: 'nodejs_jianpian',
        episodes: ['第1集', '第2集', '第39集', '第40集'],
      );

      // 历史里是第39集（index 38），但这份记录只有 4 集 —— 集的编号在两次
      // 访问之间变了，就退到最后，而不是越界交给播放器。
      expect(store.startEpisodeFor(series), 3);

      const stranger = MediaItem(
        id: 'unknown',
        title: '没看过',
        episodes: ['第1集', '第2集'],
      );
      expect(store.startEpisodeFor(stranger), 0);
    });

    test('历史按 vod id 认，不靠片名', () async {
      final store = await seededStore();
      // 同名不同 id：不是同一部，不该把别人的续播点搬过来。
      const sameName = MediaItem(id: 'other', title: '尚公主');
      expect(store.historyFor(sameName), isNull);

      const real = MediaItem(
        id: '575857',
        title: '尚公主（换了名字）',
        siteKey: 'nodejs_jianpian',
      );
      expect(store.historyFor(real)?.key, contains('575857'));

      // 同一个 vod id 但在别的站点：不是同一部。
      const otherSite = MediaItem(
        id: '575857',
        title: '尚公主',
        siteKey: 'another_site',
      );
      expect(store.historyFor(otherSite), isNull);
    });

    test('没有 vod id 的老记录只能按片名兜底', () async {
      final store = await seededStore();
      await store.putHistory(
        const HistoryEntry(
          key: 'old-source|s1|',
          sourceId: 'old-source',
          title: '老片',
          poster: '',
          episode: '第2集',
          episodeIndex: 1,
          positionMs: 1000,
          durationMs: 10000,
          updatedAt: 0,
          siteKey: 's1',
        ),
      );
      expect(
        store
            .historyFor(const MediaItem(id: 'whatever', title: '老片'))
            ?.episodeIndex,
        1,
      );
      expect(
        store.historyFor(const MediaItem(id: 'whatever', title: '别的片')),
        isNull,
      );
    });
  });

  test('continueWatching 带出可用的 vod id 与集数', () async {
    final store = await seededStore();
    final row = store.continueWatching.single;
    expect(row.media.id, '575857');
    expect(row.media.siteKey, 'nodejs_jianpian');
    expect(row.episodeIndex, 38);
    expect(row.episodeLabel, '第39集');
  });

  testWidgets('普通入口不带集数进详情，也停在历史那一集', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await seededStore();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(store: store, child: const Shell()),
      ),
    );
    await tester.pump();

    // 海报卡片/搜索结果打开详情时都不带 episodeIndex。以前 shell 把
    // null 原样交给详情页，「继续」永远显示第01集，要先回首页从「继续
    // 观看」轨道再点进去才对。这里走真实 scope，验证兜底。
    final scope = tester.widget<LcbDetailScope>(find.byType(LcbDetailScope));
    scope.open(
      MediaItem(
        id: '575857',
        title: '尚公主',
        siteKey: 'nodejs_jianpian',
        episodes: [for (var i = 1; i <= 40; i++) '第$i集'],
      ),
    );
    await tester.pump();

    expect(find.text('继续 第39集'), findsOneWidget);
  });

  test('播完返回只同步当前同一部作品的详情集数', () {
    const played = MediaItem(id: '575857', title: '尚公主');
    const detail = MediaItem(id: '575857', title: '尚公主');
    const other = MediaItem(id: 'tv2', title: '另一部');

    // 同一部：刷新成刚播的集数（第18集 = index 17）。
    expect(
      resumeEpisodeAfterPlayback(
        openDetail: detail,
        played: played,
        current: 0,
        playedEpisode: 17,
      ),
      17,
    );
    // 从首页直接播（无详情）：不动当前状态。
    expect(
      resumeEpisodeAfterPlayback(
        openDetail: null,
        played: played,
        current: 3,
        playedEpisode: 17,
      ),
      3,
    );
    // 播放中切到别的详情：不把别片的集数串进来。
    expect(
      resumeEpisodeAfterPlayback(
        openDetail: other,
        played: played,
        current: 3,
        playedEpisode: 17,
      ),
      3,
    );
    // 电影（无集数）：明确置回 null，详情页回到「播放」。
    expect(
      resumeEpisodeAfterPlayback(
        openDetail: detail,
        played: played,
        current: 0,
        playedEpisode: null,
      ),
      isNull,
    );
  });

  test('播放页 dispose 回写进度不在锁树阶段 setState', () {
    // media_kit 播放页在单测里挂不起来（缺 libmpv），但这次崩溃的契约很明确：
    // onProgress 由 PlayerPage.dispose 触发，可能正处在 finalizeTree 锁树阶段。
    // 历史写入可以同步做，详情页「继续」集数必须排到帧后，不能在锁树时 setState。
    final source = File('lib/ui/shell.dart').readAsStringSync();
    final start = source.indexOf('void _recordProgress(');
    expect(start, greaterThanOrEqualTo(0));

    // 签名里有命名参数 `{ required ... }`，先跳到真正的函数体 `{`。
    final marker = source.indexOf('}) {', start);
    expect(marker, greaterThanOrEqualTo(0));
    final open = marker + 3;
    var depth = 0;
    var close = -1;
    for (var i = open; i < source.length; i++) {
      if (source[i] == '{') depth++;
      if (source[i] == '}') {
        depth--;
        if (depth == 0) {
          close = i;
          break;
        }
      }
    }
    expect(close, greaterThan(open));

    final body = source.substring(open + 1, close);
    // 注释里会解释「不能在锁树阶段 setState」，扫描契约时要剔掉。
    final code = body
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('//'))
        .join('\n');
    final deferAt = code.indexOf('addPostFrameCallback');
    final setStateAt = code.indexOf('setState(');
    expect(deferAt, greaterThanOrEqualTo(0),
        reason: '_recordProgress 必须把 UI 同步排到帧后');
    expect(setStateAt, greaterThan(deferAt),
        reason: 'setState 只能出现在 addPostFrameCallback 回调里');
    expect(body, contains('if (!mounted || next == _detailEpisode) return;'));
  });
}
