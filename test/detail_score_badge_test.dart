import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/detail_nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/shell.dart';
import 'package:lai_cui_ba/ui/widgets/score_badge.dart';

/// 原版 1.1.9 详情页标题下方的标签行最前面有豆瓣评分标识（绿底「豆」+ 分数）。
/// 首页横幅已有同款徽标，这里验证详情页复用同一实现，且无评分时不占位。
void main() {
  Future<void> pumpDetail(WidgetTester tester, MediaItem item) async {
    // 桌面详情页在默认 800x600 下顶栏与工具栏本就会溢出，用 1.1.9 取证尺寸。
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(store: store, child: const Shell()),
      ),
    );
    await tester.pump();
    tester.widget<LcbDetailScope>(find.byType(LcbDetailScope)).open(item);
    await tester.pumpAndSettle();
  }

  MediaItem itemWith({double? score}) => MediaItem(
        id: 'score-badge-test',
        title: '尚公主',
        score: score,
        latest: '第40集',
        year: 2026,
        area: '中国大陆',
        categories: const ['剧情', '爱情', '古装'],
        episodes: const ['第40集'],
      );

  testWidgets('有评分时详情页标签行显示绿底豆标识和分数', (tester) async {
    await pumpDetail(tester, itemWith(score: 6.5));

    expect(find.byType(ScoreBadge), findsOneWidget,
        reason: '有评分时详情页应显示评分徽标');
    expect(find.text('豆'), findsOneWidget);
    expect(find.text('6.5'), findsOneWidget);
    expect(tester.widget<ScoreBadge>(find.byType(ScoreBadge)).score, 6.5);
  });

  testWidgets('无评分时详情页不显示评分标识', (tester) async {
    await pumpDetail(tester, itemWith());

    expect(find.byType(ScoreBadge), findsNothing,
        reason: '无真实评分时不显示徽标，不用占位分数');
    expect(find.text('豆'), findsNothing);
  });
}
