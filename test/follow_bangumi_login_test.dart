import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/follow_client.dart';
import 'package:lai_cui_ba/ui/widgets/follow_account_dialogs.dart';

void main() {
  testWidgets('Bangumi 登录弹框走统一外壳，令牌真实校验', (tester) async {
    FollowAccount? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showBangumiLoginDialog(
                  ctx,
                  buildClient: (token) => FollowClient(
                    platform: FollowPlatform.bangumi,
                    token: token,
                    requestBody: (uri, method, headers, body) async =>
                        jsonEncode({'username': 'bgm-user'}),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(bangumiLoginShellKey), findsOneWidget);
    expect(find.byKey(bangumiLoginCloseKey), findsOneWidget);
    expect(
      tester.widget<Container>(find.byKey(bangumiLoginShellKey))
          .constraints?.maxWidth,
      558,
      reason: 'Bangumi 登录弹框与 1.1.9 其他弹框同为 558 白卡',
    );
    expect(find.text('登录 Bangumi'), findsOneWidget);
    // 明文 33209「粘贴 Access Token」是输入框提示。
    expect(find.text('粘贴 Access Token'), findsOneWidget);

    // 空令牌不发起校验，给诚实错误。
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(find.text('请填写 Access Token'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(find.byType(TextField), 'TOKEN-X');
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    final account = result!;
    expect(account.platform, FollowPlatform.bangumi);
    expect(account.accessToken, 'TOKEN-X');
    expect(account.username, 'bgm-user');
  });
}
