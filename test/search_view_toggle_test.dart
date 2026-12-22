import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/spider_session.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/media_card.dart';

/// 顶栏田字按钮切的是「搜索结果视图」，不是「搜索哪些资源」——后者是右下角
/// 圆形悬浮按钮的职责。曾经两者都调用 showSearchSourcesSheet，顶栏按钮成了
/// 重复入口，宫格视图也就再也回不去。
void main() {
  Stream<SpiderSearchSite>? Function(String, {bool strict}) fakeSearch(
    List<String> sites,
  ) {
    return (String keyword, {bool strict = false}) async* {
      if (keyword.trim().isEmpty) return;
      for (final site in sites) {
        yield SpiderSearchSite(
          site: site,
          items: [
            MediaItem(
              id: 'v-$site',
              title: '尚公主',
              latest: '第40集(全)',
            ),
          ],
        );
      }
    };
  }

  testWidgets('the header grid button toggles grid/list, the FAB picks sources', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.searchStub = fakeSearch(const ['「盘」夸克', '「直」荐片']);

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('搜索...'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '尚公主');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // 默认是原版的海报宫格。
    expect(find.byType(PosterCard), findsWidgets);
    expect(find.text('第40集(全)'), findsNothing);

    // 顶栏田字切到列表：宫格消失，列表的备注行出现。
    await tester.tap(find.byIcon(CupertinoIcons.square_grid_2x2));
    await tester.pumpAndSettle();
    expect(find.byType(PosterCard), findsNothing);
    expect(find.text('第40集(全)'), findsWidgets);
    // 1.1.9 像素对齐后列表态图标是 rectangle_grid_1x2，旧断言的 list_bullet
    // 早已不再使用；反证它不会出现，防止视图切换退回旧图标。
    expect(find.byIcon(CupertinoIcons.rectangle_grid_1x2), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.list_bullet), findsNothing);

    // 再切回宫格。
    await tester.tap(find.byIcon(CupertinoIcons.rectangle_grid_1x2));
    await tester.pumpAndSettle();
    expect(find.byType(PosterCard), findsWidgets);
    expect(find.byIcon(CupertinoIcons.square_grid_2x2), findsOneWidget);

    // 右下角悬浮按钮仍然是「搜索哪些资源」。
    await tester.tap(find.byKey(const ValueKey('search-sources-fab')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-sources-sheet')),
      findsOneWidget,
    );
  });
}
