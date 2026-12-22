import 'dart:ui' show Size;

import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('shellPageShowsSearch keeps the global entry on home only', () {
    expect(shellPageShowsSearch(LcbPage.home), isTrue);
    for (final page in [
      LcbPage.resources,
      LcbPage.favorites,
      LcbPage.history,
      LcbPage.mine,
      LcbPage.settings,
    ]) {
      expect(shellPageShowsSearch(page), isFalse, reason: page.name);
    }
  });

  testWidgets('the right-side movie search entry only renders on home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();

    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    const entry = ValueKey('global-search-entry');
    expect(find.byKey(entry), findsOneWidget, reason: 'home keeps it');

    for (final label in ['资源', '我的', '设置']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(find.byKey(entry), findsNothing, reason: label);
    }

    await tester.tap(find.text('首页').last);
    await tester.pumpAndSettle();
    expect(find.byKey(entry), findsOneWidget, reason: 'home gets it back');
  });
}
