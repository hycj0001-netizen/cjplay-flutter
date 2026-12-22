import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/follow_client.dart';

/// 假 HTTP：按 (method, path) 返回预设响应，并记录请求体供断言。
class _FakeHttp {
  _FakeHttp(this._responses);

  final Map<String, String> _responses;
  final List<(String, String, String)> calls = [];

  Future<String> call(Uri uri, String method, Map<String, String> headers, String body) async {
    calls.add((method, uri.path, body));
    final key = '$method ${uri.path}';
    final response = _responses[key] ?? _responses[uri.path];
    if (response == null) {
      throw HttpException('no fake for $key', uri: uri);
    }
    if (response.startsWith('HTTP ')) {
      // 与生产的 _defaultRequestBody 一致：非 2xx 抛出纯正文作为 message。
      throw HttpException(response.substring(5), uri: uri);
    }
    return response;
  }
}

void main() {
  group('Trakt 设备码授权', () {
    test('申请设备码解析验证码与授权地址', () async {
      final http = _FakeHttp({
        'POST /oauth/device/code': jsonEncode({
          'device_code': 'DEV123',
          'user_code': 'ABCD-1234',
          'verification_url': 'https://auth.trakt.tv/activate',
          'expires_in': 600,
          'interval': 5,
        }),
      });
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: '',
        clientId: 'TEST-ID',
        requestBody: http.call,
      );
      final device = await client.requestDeviceCode();
      expect(device.deviceCode, 'DEV123');
      expect(device.userCode, 'ABCD-1234');
      expect(device.verificationUrl, 'https://auth.trakt.tv/activate');
      expect(device.expiresIn, 600);
      expect(device.interval, 5);
      expect(http.calls.single.$2, '/oauth/device/code');
    });

    test('没有验证码时如实报错', () async {
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: '',
        clientId: 'TEST-ID',
        requestBody: (uri, method, headers, body) async => jsonEncode({'device_code': ''}),
      );
      expect(client.requestDeviceCode(), throwsA(isA<FormatException>()));
    });

    test('轮询：待授权 / 放慢 / 过期 / 拒绝 各自正确表达', () async {
      for (final entry in {
        'authorization_pending': (true, false, false, false),
        'slow_down': (false, true, false, false),
        'expired_token': (false, false, true, false),
        'access_denied': (false, false, false, true),
      }.entries) {
        final client = FollowClient(
          platform: FollowPlatform.trakt,
          token: '',
          // Trakt 待授权/放慢/过期/拒绝都返回非 2xx，生产的 _defaultRequestBody
          // 会抛 HttpException(message=正文)，这里如实模拟。
          requestBody: (uri, method, headers, body) async =>
              throw HttpException(jsonEncode({'error': entry.key}), uri: uri),
        );
        final result = await client.pollDeviceToken('DEV123');
        expect(result.isPending, entry.value.$1, reason: entry.key);
        expect(result.shouldSlowDown, entry.value.$2, reason: entry.key);
        expect(result.isExpired, entry.value.$3, reason: entry.key);
        expect(result.isDenied, entry.value.$4, reason: entry.key);
      }
    });

    test('轮询成功返回令牌与刷新令牌', () async {
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: '',
        requestBody: (uri, method, headers, body) async => jsonEncode({
          'access_token': 'TOKEN123',
          'refresh_token': 'REFRESH123',
          'expires_in': 7776000,
        }),
      );
      final result = await client.pollDeviceToken('DEV123');
      expect(result.isSuccess, isTrue);
      expect(result.token, 'TOKEN123');
      expect(result.refreshToken, 'REFRESH123');
      expect(result.expiresIn, 7776000);
    });

    test('轮询返回非 JSON 时当待授权，不当失败', () async {
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: '',
        // 200 但正文不是 JSON（比如临时 HTML 页）→ 当待授权，继续轮询。
        requestBody: (uri, method, headers, body) async => '<html>pending</html>',
      );
      final result = await client.pollDeviceToken('DEV123');
      expect(result.isPending, isTrue);
    });
  });

  group('追更列表与操作', () {
    test('Trakt watchlist 解析出追更条目', () async {
      final http = _FakeHttp({
        'GET /sync/watchlist/shows': jsonEncode([
          {
            'rank': 1,
            'show': {
              'title': '破坏',
              'ids': {'trakt': 16, 'tmdb': 1396, 'slug': 'breaking-bad'},
            },
          },
        ]),
      });
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: 'TOKEN',
        requestBody: http.call,
      );
      final follows = await client.fetchFollows();
      expect(follows, hasLength(1));
      expect(follows.single.title, '破坏');
      expect(follows.single.externalId, '16');
      expect(follows.single.tmdbId, '1396');
      expect(follows.single.platform, FollowPlatform.trakt);
    });

    test('Bangumi 在看收藏解析出追更条目', () async {
      final http = _FakeHttp({
        'GET /v0/users/-/collections': jsonEncode([
          {
            'type': 3,
            'subject': {
              'id': 253,
              'name': '進撃の巨人',
              'name_cn': '进击的巨人',
              'images': {'common': 'https://img.example/poster.jpg'},
            },
          },
        ]),
      });
      final client = FollowClient(
        platform: FollowPlatform.bangumi,
        token: 'TOKEN',
        requestBody: http.call,
      );
      final follows = await client.fetchFollows();
      expect(follows, hasLength(1));
      expect(follows.single.title, '进击的巨人');
      expect(follows.single.externalId, '253');
      expect(follows.single.poster, 'https://img.example/poster.jpg');
    });

    test('Trakt 加入追更用 tmdb id', () async {
      final http = _FakeHttp({'POST /sync/watchlist': '{}'});
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: 'TOKEN',
        requestBody: http.call,
      );
      await client.addFollow(externalId: '16', tmdbId: '1396');
      expect(http.calls.single.$3, contains('"tmdb":"1396"'));
    });

    test('Trakt 取消追更走 remove 端点', () async {
      final http = _FakeHttp({'POST /sync/watchlist/remove': '{}'});
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: 'TOKEN',
        requestBody: http.call,
      );
      await client.removeFollow(externalId: '16');
      expect(http.calls.single.$2, '/sync/watchlist/remove');
    });

    test('Bangumi 取消追更标为搁置 type=4', () async {
      final http = _FakeHttp({'POST /v0/users/-/collections/253': '{}'});
      final client = FollowClient(
        platform: FollowPlatform.bangumi,
        token: 'TOKEN',
        requestBody: http.call,
      );
      await client.removeFollow(externalId: '253');
      expect(http.calls.single.$3, contains('"type":4'));
    });
  });

  group('追剧日历', () {
    test('Trakt 日历解析剧集更新', () async {
      final http = _FakeHttp({
        'GET /calendars/my/shows/2026-12-03/7': jsonEncode([
          {
            'air_date': '2026-12-04',
            'show': {'title': '某剧', 'ids': {'trakt': 42}},
            'episode': {'season': 2, 'number': 5, 'title': '第五集'},
          },
        ]),
      });
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: 'TOKEN',
        requestBody: http.call,
      );
      final calendar = await client.fetchCalendar(
        nowMs: DateTime.utc(2026, 12, 3, 12).millisecondsSinceEpoch,
      );
      expect(calendar, hasLength(1));
      expect(calendar.single.showTitle, '某剧');
      expect(calendar.single.episodeLabel, 'S2E5');
      expect(calendar.single.airDate, '2026-12-04');
      expect(calendar.single.followKey, 'follow-trakt-42');
    });
  });

  group('账号验证', () {
    test('Trakt 用户名回显', () async {
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: 'TOKEN',
        requestBody: (uri, method, headers, body) async =>
            jsonEncode({'username': 'lcb-user'}),
      );
      expect(await client.traktUsername(), 'lcb-user');
    });

    test('Bangumi 用户名回显', () async {
      final client = FollowClient(
        platform: FollowPlatform.bangumi,
        token: 'TOKEN',
        requestBody: (uri, method, headers, body) async =>
            jsonEncode({'username': 'lcb-user'}),
      );
      expect(await client.bangumiUsername(), 'lcb-user');
    });

    test('刷新令牌成功返回新 token', () async {
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: '',
        requestBody: (uri, method, headers, body) async => jsonEncode({
          'access_token': 'NEWTOKEN',
          'refresh_token': 'NEWREFRESH',
          'expires_in': 7776000,
        }),
      );
      final result = await client.refreshTraktToken('OLD');
      expect(result.isSuccess, isTrue);
      expect(result.token, 'NEWTOKEN');
      expect(result.refreshToken, 'NEWREFRESH');
    });
  });

  group('设备码授权页', () {
    test('授权链接把验证码拼进路径，用户打开即预填', () async {
      final http = _FakeHttp({
        'POST /oauth/device/code': jsonEncode({
          'device_code': 'DEV',
          'user_code': 'W42HNW72',
          'verification_url': 'https://trakt.tv/activate',
          'expires_in': 600,
          'interval': 5,
        }),
      });
      final client = FollowClient(
        platform: FollowPlatform.trakt,
        token: '',
        clientId: 'TEST-ID',
        requestBody: http.call,
      );
      final device = await client.requestDeviceCode();
      expect(
        device.authorizationUrl,
        'https://auth.trakt.tv/activate/W42HNW72',
      );
    });
  });
}
