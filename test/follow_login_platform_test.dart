import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/follow_account_dialogs.dart';

void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  Future<void> open(
    WidgetTester tester,
    AppStore store,
    ValueChanged<FollowPlatform?> onPicked,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                final picked = await showLoginPlatformDialog(ctx, store: store);
                onPicked(picked);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('选择平台弹框走统一外壳，两卡显示真实登录状态',
      (tester) async {
    final store = await freshStore();
    await open(tester, store, (_) {});

    expect(find.byKey(loginPlatformShellKey), findsOneWidget);
    expect(find.byKey(loginPlatformCloseKey), findsOneWidget);
    expect(
      tester.widget<Container>(find.byKey(loginPlatformShellKey))
          .constraints?.maxWidth,
      558,
      reason: '1.1.9「选择平台」弹框是标准 558 白卡',
    );
    expect(find.text('选择平台'), findsOneWidget);
    expect(find.text('Trakt'), findsOneWidget);
    expect(find.text('Bangumi'), findsOneWidget);
    // 未登录时如实说明，不造假。
    expect(find.text('还没有登录（设置 → 账号管理）'), findsNWidgets(2));
    // 原生平台选择卡是右箭头，不是底部 TextButton。
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('点 Trakt 卡返回 trakt', (tester) async {
    final store = await freshStore();
    FollowPlatform? picked;
    await open(tester, store, (p) => picked = p);

    await tester.tap(find.byKey(loginPlatformTraktKey));
    await tester.pumpAndSettle();
    expect(picked, FollowPlatform.trakt);
  });

  testWidgets('点 Bangumi 卡返回 bangumi', (tester) async {
    final store = await freshStore();
    FollowPlatform? picked;
    await open(tester, store, (p) => picked = p);

    await tester.tap(find.byKey(loginPlatformBangumiKey));
    await tester.pumpAndSettle();
    expect(picked, FollowPlatform.bangumi);
  });

  testWidgets('点右上关闭钮返回 null', (tester) async {
    final store = await freshStore();
    FollowPlatform? picked = FollowPlatform.trakt; // 哨兵值
    await open(tester, store, (p) => picked = p);

    await tester.tap(find.byKey(loginPlatformCloseKey));
    await tester.pumpAndSettle();
    expect(picked, isNull);
  });
}
