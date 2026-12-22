import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/detail_nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/shell.dart';

/// 手机端详情页超长片名不能把标题栏右侧的 TMDB 胶囊挤出屏幕。
/// 回归：标题原来用 Flexible(flex: 0)（Row 内按无约束宽度布局），Text 取
/// 完整片名，长标题会把 TMDB 顶到屏幕外只剩一角。
void main() {
  const phoneWidth = 393.0;

  Future<void> pumpPhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(phoneWidth, 852);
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
  }

  void openLongDetail(WidgetTester tester, String title) {
    final scope = tester.widget<LcbDetailScope>(find.byType(LcbDetailScope));
    scope.open(
      MediaItem(
        id: 'long-title',
        title: title,
        siteKey: 'site-a',
        episodes: const ['第1集'],
      ),
    );
  }

  testWidgets('手机超长标题省略号收住，TMDB 胶囊完整留在屏幕内', (tester) async {
    await pumpPhone(tester);
    // 比截图里《命运扳机》双生测试前瞻特别节目更长，确保必定溢出旧布局。
    openLongDetail(tester, '《命运扳机》双生测试前瞻特别节目加长纪念典藏完整版');
    await tester.pumpAndSettle();

    final tmdb = find.byKey(const ValueKey('detail-tmdb-button'));
    expect(tmdb, findsOneWidget, reason: '详情页顶栏应有 TMDB 胶囊');
    final rect = tester.getRect(tmdb);
    expect(rect.right, lessThanOrEqualTo(phoneWidth),
        reason: 'TMDB 胶囊不能被超长标题挤出屏幕右缘（实际 right=${rect.right}）');
    expect(rect.left, greaterThanOrEqualTo(0),
        reason: 'TMDB 胶囊不能被挤出屏幕左缘');
    expect(tester.takeException(), isNull,
        reason: '超长标题不应触发 RenderFlex overflow');
  });
}
