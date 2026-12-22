import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/services/skip_rule.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/episode_panel.dart';
import 'package:lai_cui_ba/ui/widgets/outline_grid_fab.dart';
import 'package:lai_cui_ba/ui/widgets/skip_panel.dart';

/// 液态玻璃开关原来只覆盖播放页底栏和六个面板；选集、片头片尾与两个悬浮
/// 按钮切过去后没有模糊。这里锁住新增三处也能跟着开关生效。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppStore> storeWithGlass(bool on) async {
    final store = await AppStore.load();
    await store.updateSettings(store.settings.copyWith(liquidGlass: on));
    return store;
  }

  Widget wrap(AppStore store, Widget child) => StoreScope(
    store: store,
    child: MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: child),
      ),
    ),
  );

  testWidgets('选集抽屉跟着液态玻璃开关加背景模糊', (tester) async {
    final store = await storeWithGlass(true);
    await tester.pumpWidget(
      wrap(
        store,
        EpisodePanel(
          episodes: const ['第1集', '第2集'],
          currentIndex: 0,
          onPick: (_) {},
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);

    await store.updateSettings(store.settings.copyWith(liquidGlass: false));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('第1集'), findsOneWidget);
  });

  testWidgets('片头片尾面板跟着液态玻璃开关加背景模糊', (tester) async {
    const global = SkipRule(
      intro: Duration(seconds: 90),
      outro: Duration(seconds: 60),
    );
    final store = await storeWithGlass(true);
    await tester.pumpWidget(
      wrap(
        store,
        SkipPanel(
          global: global,
          own: SkipOverride.none,
          effective: global,
          enabled: true,
          onPicked: (_) {},
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);

    await store.updateSettings(store.settings.copyWith(liquidGlass: false));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('本剧片头片尾'), findsOneWidget);
  });

  testWidgets('悬浮按钮开启玻璃后加背景模糊，关闭恢复原来的镂空单层', (tester) async {
    final store = await storeWithGlass(true);
    const fabKey = ValueKey('glass-fab');
    await tester.pumpWidget(
      wrap(
        store,
        LcbOutlineGridFab(buttonKey: fabKey, onTap: () {}),
      ),
    );
    final fab = find.byKey(fabKey);
    expect(fab, findsOneWidget);
    expect(
      find.descendant(of: fab, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    expect(tester.getSize(fab), const Size(48, 48));

    await store.updateSettings(store.settings.copyWith(liquidGlass: false));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: fab, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    final decoration =
        tester.widget<Container>(fab).decoration! as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color!.a, lessThanOrEqualTo(0.10));
    expect(tester.takeException(), isNull);
  });
}
