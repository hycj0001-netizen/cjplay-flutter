import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/detail_nav.dart';
import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/pages/common_pages.dart';
import 'package:lai_cui_ba/ui/widgets/hero_banner.dart';
import 'package:lai_cui_ba/ui/widgets/source_switch_dialog.dart'
    show SourceSwitchTab, showSourceSwitchDialog;

MediaItem _item(String id, String title) =>
    MediaItem(id: id, title: title, tag: '正片');

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(411, 880);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  return AppStore.load();
}

void main() {
  testWidgets('手机轮播：左滑切到下一张，右滑回上一张', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HeroBanner(items: [
          _item('a', '第一部'),
          _item('b', '第二部'),
          _item('c', '第三部'),
        ]),
      ),
    ));
    await tester.pump();
    expect(find.text('第一部'), findsOneWidget);

    final rect = tester.getRect(find.byType(HeroBanner));
    // Start near the top edge (above the poster/actions) so the drag is not
    // claimed by the play/detail buttons' own gesture detectors.
    final start = Offset(rect.center.dx, rect.top + 8);
    await tester.flingFrom(start, const Offset(-160, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('第二部'), findsOneWidget);

    await tester.flingFrom(start, const Offset(160, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('第一部'), findsOneWidget);

    await tester.pumpWidget(const SizedBox()); // flush the 7s autoplay timer
  });

  testWidgets('手机轮播：正片标签不撑满整行', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: HeroBanner(items: [_item('a', '片')])),
    ));
    await tester.pump();

    // Measure the decorated Container, not the Text inside it. With
    // Row(mainAxisSize.min) the pill hugs its text; the old Wrap-based layout
    // stretched this Container across the whole copy column (~330px).
    final tagContainer = find.ancestor(
      of: find.text('正片'),
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration,
      ),
    );
    expect(tester.getSize(tagContainer).width, lessThan(80));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('手机换站打开合并弹框，外壳随窄屏收窄不溢出', (tester) async {
    _phone(tester);
    final store = await _store();
    await tester.pumpWidget(StoreScope(
      store: store,
      child: const MaterialApp(home: Scaffold(body: SizedBox())),
    ));
    // showSourceSwitchDialog awaits the dialog's pop; do NOT await it here or
    // the test hangs waiting for a close that never comes.
    // ignore: unawaited_futures
    showSourceSwitchDialog(
      tester.element(find.byType(Scaffold)),
      initialTab: SourceSwitchTab.platform,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('source-switch-shell')), findsOneWidget);
    expect(find.text('切换平台'), findsOneWidget);
    final shell = find.byKey(const ValueKey('source-switch-shell'));
    expect(tester.getSize(shell).width, lessThanOrEqualTo(411 - 48));
  });

  testWidgets('手机历史行宽度占满内容列（与资源页一致）', (tester) async {
    _phone(tester);
    AppStore.seedSampleUserData = true;
    AppStore.seedSampleSource = true;
    addTearDown(() {
      AppStore.seedSampleUserData = false;
      AppStore.seedSampleSource = false;
    });
    final store = await _store();
    expect(store.history, isNotEmpty);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StoreScope(
          store: store,
          child: LcbDetailScope(
            open: (_, {int? episodeIndex}) {},
            child: const HistoryPage(),
          ),
        ),
      ),
    ));
    await tester.pump();

    final title = find.text(store.history.first.title).first;
    final card = find.ancestor(
      of: title,
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration,
      ),
    );
    // 411 - 2*16 page padding. The old hard-coded 347px card left ~48px of
    // empty gutter on each side of a phone.
    expect(tester.getSize(card).width, 411 - 32);
  });

  testWidgets('轮播项变少后旧索引不再越界', (tester) async {
    _phone(tester);
    Widget banner(List<MediaItem> items) => MaterialApp(
      home: Scaffold(body: HeroBanner(items: items)),
    );
    final four = [
      _item('a', '第一部'),
      _item('b', '第二部'),
      _item('c', '第三部'),
      _item('d', '第四部'),
    ];
    await tester.pumpWidget(banner(four));
    await tester.pump();

    // 滑到最后一格（_index = 3），此时 State 记住的是旧位置。
    final rect = tester.getRect(find.byType(HeroBanner));
    final start = Offset(rect.center.dx, rect.top + 8);
    for (var i = 0; i < 3; i++) {
      await tester.flingFrom(start, const Offset(-160, 0), 1200);
      await tester.pumpAndSettle();
    }
    expect(find.text('第四部'), findsOneWidget);

    // 热重载/数据刷新后源返回的片单变短：items 只剩 3 个，_index 仍是 3。
    await tester.pumpWidget(banner(four.sublist(0, 3)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('第三部'), findsOneWidget);

    await tester.pumpWidget(const SizedBox()); // flush the 7s autoplay timer
  });
}
