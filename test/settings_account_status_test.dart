import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  Future<AppStore> pumpSettings(
    WidgetTester tester, {
    String tmdbKey = '',
    bool traktLoggedIn = false,
    bool bangumiLoggedIn = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await AppStore.load();
    if (tmdbKey.isNotEmpty) {
      await store.updateSettings(
        store.settings.copyWith(tmdbApiKey: tmdbKey),
      );
    }
    if (traktLoggedIn) {
      await store.saveFollowAccount(
        const FollowAccount(
          platform: FollowPlatform.trakt,
          accessToken: 'TOKEN-T',
          username: 'trakt-user',
        ),
      );
    }
    if (bangumiLoggedIn) {
      await store.saveFollowAccount(
        const FollowAccount(
          platform: FollowPlatform.bangumi,
          accessToken: 'TOKEN-B',
          username: 'bgm-user',
        ),
      );
    }
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.byKey(const ValueKey('shell-nav-item-settings')));
    await tester.pumpAndSettle();
    return store;
  }

  Future<Finder> accountRow(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('settings-account-row'));
    await tester.scrollUntilVisible(
      row,
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    return row;
  }

  testWidgets('账号管理行：什么都没配置时如实写都未配置', (tester) async {
    await pumpSettings(tester);
    final row = await accountRow(tester);
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('都未配置')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('账号管理行：配了 TMDB 显示已设置', (tester) async {
    await pumpSettings(tester, tmdbKey: 'KEY-123');
    final row = await accountRow(tester);
    expect(
      find.descendant(of: row, matching: find.text('TMDB')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('账号管理行：登录一个平台与两个平台分别显示真实数量', (tester) async {
    await pumpSettings(tester, traktLoggedIn: true);
    var row = await accountRow(tester);
    expect(
      find.descendant(of: row, matching: find.text('1 个已登录')),
      findsOneWidget,
    );

    await pumpSettings(
      tester,
      tmdbKey: 'KEY-123',
      traktLoggedIn: true,
      bangumiLoggedIn: true,
    );
    row = await accountRow(tester);
    expect(
      find.descendant(of: row, matching: find.text('TMDB · 2 个已登录')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
