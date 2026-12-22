import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/source_dialogs.dart';

/// 1.1.9 取证：单删与批删共用 558x168 白卡，问句标题 + 一行配置说明 +
/// 取消(#ECECED) / 删除(#FF3B30) 双按钮；取消和右上 X 不动数据。
void main() {
  const first = SourceInfo(
    id: 'first',
    type: 'tvbox',
    name: '豆儿猫源',
    url: 'https://example.com/first.json',
  );
  const second = SourceInfo(
    id: 'second',
    type: 'tvbox',
    name: '另一个源',
    url: 'https://example.com/second.json',
  );

  Future<AppStore> store() async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    for (final source in store.sources.toList()) {
      await store.removeSource(source.id);
    }
    await store.addSource(first);
    await store.addSource(second);
    return store;
  }

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> open(WidgetTester tester, AppStore store) async {
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showDeleteSourceDialog(context, first),
                  child: const Text('单删'),
                ),
                TextButton(
                  onPressed: () => showDeleteSourcesConfirm(
                    context,
                    const ['first', 'second'],
                  ),
                  child: const Text('批删'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Finder dialogButton(String label) => find.descendant(
        of: find.byType(Dialog),
        matching: find.text(label),
      );

  testWidgets('单个删除：原版问句、说明和双按钮，取消不动数据', (tester) async {
    viewport(tester);
    final appStore = await store();
    await open(tester, appStore);

    await tester.tap(find.text('单删'));
    await tester.pumpAndSettle();

    expect(find.text('删除“豆儿猫源”？'), findsOneWidget);
    expect(find.text('会一并移除这条配置拆分出的直播，不影响服务器上的内容。'), findsOneWidget);
    expect(find.text('删除资源'), findsNothing);
    expect(find.text('收藏和历史不受影响'), findsNothing);
    expect(dialogButton('取消'), findsOneWidget);
    expect(dialogButton('删除'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('delete-confirm-card'))),
      const Size(558, 172),
    );
    expect(tester.getSize(find.ancestor(
      of: dialogButton('删除'),
      matching: find.byType(Container),
    ).first).height, 50);

    await tester.tap(dialogButton('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(appStore.sources.length, 2);
  });

  testWidgets('批量删除：标题带选中数量，确认才返回 true', (tester) async {
    viewport(tester);
    final appStore = await store();
    bool? confirmed;
    await tester.pumpWidget(
      StoreScope(
        store: appStore,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                confirmed = await showDeleteSourcesConfirm(
                  context,
                  const ['first', 'second'],
                );
              },
              child: const Text('批删'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('批删'));
    await tester.pumpAndSettle();

    expect(find.text('删除选中的 2 个资源？'), findsOneWidget);
    expect(find.text('会一并移除这些配置拆分出的直播，不影响服务器上的内容。'), findsOneWidget);
    expect(find.text('删除 2 个'), findsNothing);
    expect(dialogButton('取消'), findsOneWidget);
    expect(dialogButton('删除'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('delete-confirm-card'))),
      const Size(558, 172),
    );

    await tester.tap(dialogButton('取消'));
    await tester.pumpAndSettle();
    expect(confirmed, isNot(true));
    expect(appStore.sources.length, 2);

    await tester.tap(find.text('批删'));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton('删除'));
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
  });
}
