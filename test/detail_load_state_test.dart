import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/detail_page.dart';

/// 轻量卡进详情页要补拉剧集，这一跳可能很慢或失败。以前剧集没到时
/// 海报下方一片空白，用户分不清加载中/失败/真没剧集。三态必须各自可见，
/// 失败要能重试，且不能影响「卡片自带剧集」的正常详情页。
void main() {
  const item = MediaItem(id: 'v1', title: '此刻的生活');

  Future<AppStore> makeStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  Future<void> pumpDetail(
    WidgetTester tester, {
    required AppStore store,
    bool loading = false,
    String? error,
    VoidCallback? onRetry,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: DetailPage(
            item: item,
            detailLoading: loading,
            detailError: error,
            onRetryDetail: onRetry,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('补拉中显示「正在获取剧集」和进度圈，不显示重试', (tester) async {
    final store = await makeStore();
    await pumpDetail(tester, store: store, loading: true);

    expect(find.text('正在获取剧集…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('补拉失败显示原因与重试按钮，点按回调生效', (tester) async {
    final store = await makeStore();
    var retried = 0;
    await pumpDetail(
      tester,
      store: store,
      error: '这个平台没有返回剧集列表，可能是暂时不可用。',
      onRetry: () => retried++,
    );

    expect(find.text('这个平台没有返回剧集列表，可能是暂时不可用。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(retried, 1);
  });

  testWidgets('补拉完成但确实无剧集，显示空态而不是 loading', (tester) async {
    final store = await makeStore();
    await pumpDetail(tester, store: store);

    expect(find.text('正在获取剧集…'), findsNothing);
    expect(find.text('这个平台没有提供剧集列表'), findsOneWidget);
    expect(find.text('重试'), findsNothing, reason: '没有补拉失败就不给重试');
  });

  testWidgets('卡片自带剧集时正常显示选集，不出现任何补拉状态', (tester) async {
    final store = await makeStore();
    const withEpisodes = MediaItem(
      id: 'v2',
      title: '剧集',
      episodes: ['第1集', '第2集'],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: const DetailPage(item: withEpisodes, detailLoading: true),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('第1集'), findsOneWidget);
    expect(find.text('正在获取剧集…'), findsNothing,
        reason: '有剧集时 loading 不能被画出来占据选集区');
  });
}
