import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/follow_client.dart';
import 'package:lai_cui_ba/ui/widgets/follow_account_dialogs.dart';

void main() {
  Future<FollowAccount?> openDialog(
    WidgetTester tester, {
    required FollowClient Function() buildClient,
    Future<String> Function(String token)? usernameLookup,
    Duration pumpAfter = const Duration(milliseconds: 100),
  }) async {
    FollowAccount? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showTraktLoginDialog(
                  context,
                  buildClient: buildClient,
                  usernameLookup: usernameLookup,
                );
              },
              child: const Text('登录'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('登录'));
    await tester.pump();
    await tester.pump(pumpAfter);
    return result;
  }

  FollowClient fakeClient({
    required Map<String, String> responses,
    void Function(String body)? onDeviceCode,
  }) => FollowClient(
    platform: FollowPlatform.trakt,
    token: '',
    requestBody: (uri, method, headers, body) async {
      if (uri.path == '/oauth/device/code') onDeviceCode?.call(body);
      final response = responses[uri.path];
      if (response == null) throw StateError('no fake for ${uri.path}');
      return response;
    },
  );

  String deviceCodeResponse(String userCode) => jsonEncode({
    'device_code': 'DEV',
    'user_code': userCode,
    'expires_in': 600,
    'interval': 30,
  });

  testWidgets('内置 Client ID：点登录直接申请设备码，不留填参步骤', (tester) async {
    var requests = 0;
    String? sentBody;
    await openDialog(
      tester,
      buildClient: () => fakeClient(
        responses: {
          '/oauth/device/code': deviceCodeResponse('ABCD-1234'),
        },
        onDeviceCode: (body) {
          requests++;
          sentBody = body;
        },
      ),
    );

    expect(requests, 1, reason: '点登录应立即用内置 Client ID 申请设备码');
    expect(sentBody, contains(FollowClient.traktClientId));
    expect(find.byType(TextField), findsNothing, reason: '不应让用户填任何参数');
    expect(find.textContaining('这个安装包没有内置'), findsNothing);
    expect(find.text('ABCD-1234'), findsOneWidget);
  });

  testWidgets('原版授权界面：分秒倒计时、打开授权页、点验证码复制', (tester) async {
    await openDialog(
      tester,
      buildClient: () => fakeClient(
        responses: {
          '/oauth/device/code': deviceCodeResponse('WXYZ-5678'),
        },
      ),
    );

    expect(find.byKey(traktLoginShellKey), findsOneWidget);
    expect(find.byKey(traktLoginCloseKey), findsOneWidget);
    expect(
      tester.widget<Container>(find.byKey(traktLoginShellKey))
          .constraints?.maxWidth,
      558,
      reason: '1.1.9 设备码弹窗是标准 558 白卡',
    );
    expect(find.textContaining('等待授权 剩余 10:00'), findsOneWidget);
    expect(find.text('打开授权页'), findsOneWidget);
    // 1.1.9 实拍（154022.png）双按钮在灰卡片内，取消按钮不能省。
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('在浏览器中授权'), findsOneWidget);

    String? opened;
    followOpenBrowserOverride = (url) => opened = url;
    addTearDown(() => followOpenBrowserOverride = null);
    await tester.tap(find.text('打开授权页'));
    await tester.pump();
    expect(opened, 'https://auth.trakt.tv/activate/WXYZ-5678');
  });

  testWidgets('登录成功后回传的账号带内置 Client ID，供两端互通', (tester) async {
    var tokenQueries = 0;
    final account = await openDialog(
      tester,
      pumpAfter: const Duration(seconds: 31),
      buildClient: () => fakeClient(
        responses: {
          '/oauth/device/code': deviceCodeResponse('ABCD-1234'),
          '/oauth/device/token': jsonEncode({
            'access_token': 'TOKEN',
            'refresh_token': 'REFRESH',
            'expires_in': 604800,
          }),
        },
      ),
      usernameLookup: (token) async {
        tokenQueries++;
        expect(token, 'TOKEN');
        return 'trakt-user';
      },
    );

    expect(account, isNotNull);
    expect(account!.accessToken, 'TOKEN');
    expect(account.username, 'trakt-user');
    expect(account.clientId, FollowClient.traktClientId);
    expect(tokenQueries, 1);
  });

  test('服务层：内置 Client ID 用于设备码申请', () async {
    String? sentBody;
    final client = FollowClient(
      platform: FollowPlatform.trakt,
      token: '',
      requestBody: (uri, method, headers, body) async {
        sentBody = body;
        return jsonEncode({'device_code': 'DEV', 'user_code': 'CODE'});
      },
    );
    await client.requestDeviceCode();
    expect(sentBody, contains(FollowClient.traktClientId));
  });
}
