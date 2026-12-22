import 'dart:ui' show Size;

import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart' show LcbChoiceDialog;
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _storeWithFavorite() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await store.toggleFavorite(const FavoriteEntry(
    key: 'src|nodejs_jianpian|9',
    sourceId: 'src',
    title: '测试收藏影片',
    poster: '',
    siteKey: 'nodejs_jianpian',
    vodId: '9',
    latest: '共 2 集',
  ));
  return store;
}

Future<void> _openFavorites(WidgetTester tester, AppStore store, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('我的').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('收藏').last);
  await tester.pumpAndSettle();
  expect(find.text('测试收藏影片'), findsOneWidget);
}

void main() {
  const moreButton = ValueKey('poster-more-button');

  testWidgets('phone ⋯ opens the 1.1.9 dialog with move and cancel actions', (
    tester,
  ) async {
    final store = await _storeWithFavorite();
    await store.createFavoriteFolder('好看的电视');
    await _openFavorites(tester, store, const Size(411, 915));

    expect(find.byKey(moreButton), findsOneWidget);
    await tester.tap(find.byKey(moreButton));
    await tester.pumpAndSettle();

    // White choice dialog: title is the film name, move-to-folder rows plus a
    // red 取消收藏 row, no check marks (动作型弹框).
    expect(find.byKey(LcbChoiceDialog.shellKey), findsOneWidget);
    expect(find.text('测试收藏影片'), findsWidgets);
    expect(find.text('移动到“好看的电视”'), findsOneWidget);
    expect(find.text('取消收藏'), findsOneWidget);
    expect(find.byKey(LcbChoiceDialog.closeKey), findsOneWidget);

    // Tapping 取消收藏 removes the entry for real.
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();
    expect(store.favorites, isEmpty);
    expect(find.text('测试收藏影片'), findsNothing);
  });

  testWidgets('move-to-folder action persists the new folderId', (tester) async {
    final store = await _storeWithFavorite();
    await store.createFavoriteFolder('好看的电视');
    await _openFavorites(tester, store, const Size(411, 915));

    await tester.tap(find.byKey(moreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移动到“好看的电视”'));
    await tester.pumpAndSettle();

    final folderId = store.favoriteFolders.last.id;
    expect(store.favorites.single.folderId, folderId);
    // Reopen from a fresh load: the move survived persistence.
    final reloaded = await AppStore.load();
    expect(reloaded.favorites.single.folderId, folderId);
  });

  testWidgets('desktop hides the more button until hover', (tester) async {
    final store = await _storeWithFavorite();
    await _openFavorites(tester, store, const Size(1360, 860));

    expect(find.byKey(moreButton), findsNothing);
  });
}
