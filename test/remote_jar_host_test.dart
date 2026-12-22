import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/remote_jar_host.dart';
import 'package:lai_cui_ba/services/source_host.dart';

/// A stand-in for the Android compat host: records every request and answers
/// from a queue of canned replies.
class _FakeCompatHost {
  _FakeCompatHost._(this._server);

  final HttpServer _server;
  final List<Map<String, dynamic>> requests = [];
  final List<String> tokens = [];

  /// The declared body length per request. The real host answers
  /// `400 Invalid request size` when this is missing, which is what a chunked
  /// Dart request looks like.
  final List<int?> lengths = [];

  /// (status, body) pairs, consumed in order.
  final List<(int, String)> replies = [];

  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/rpc');

  static Future<_FakeCompatHost> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final host = _FakeCompatHost._(server);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      host.requests.add(jsonDecode(body) as Map<String, dynamic>);
      host.tokens.add(request.headers.value('x-host-token') ?? '');
      host.lengths.add(request.contentLength);
      final reply = host.replies.isEmpty
          ? (400, '{"error":"Invalid Android host request"}')
          : host.replies.removeAt(0);
      request.response
        ..statusCode = reply.$1
        ..headers.contentType = ContentType('application', 'json', charset: 'utf-8')
        ..write(reply.$2);
      await request.response.close();
    });
    return host;
  }

  Future<void> stop() => _server.close(force: true);
}

const _invalid = (400, '{"error":"Invalid Android host request"}');

void main() {
  late _FakeCompatHost fake;

  setUp(() async {
    fake = await _FakeCompatHost.start();
  });

  tearDown(() async {
    await fake.stop();
  });

  test('start() proves auth with a deliberately invalid method', () async {
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'a' * 64,
      jarPathFor: (address) async => '/guest/$address.jar',
    );

    await host.start();

    expect(fake.requests, hasLength(1));
    expect(fake.requests.single['method'], 'ping');
    expect(fake.tokens.single, 'a' * 64);
    expect(host.isRunning, isTrue);
  });

  test('a 403 says the token disagrees instead of "no answer"', () async {
    // Two: one for start(), one for the ping() below.
    fake.replies.addAll([
      (403, '{"error":"Forbidden"}'),
      (403, '{"error":"Forbidden"}'),
    ]);
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'b' * 64,
      jarPathFor: (address) async => '/guest/x.jar',
    );

    await expectLater(
      host.start(),
      throwsA(
        isA<SourceHostException>().having(
          (e) => e.message,
          'message',
          contains('token'),
        ),
      ),
    );
    expect(host.isRunning, isFalse);
    expect(await host.ping(), isNull);
  });

  test('a 403 re-delivers the token and retries the same request once', () async {
    // The token lives in memory only, so a client restart mints a new one while
    // the guest still honours the previous `am start`. The host must heal that
    // by re-delivering instead of leaving every call 403 for ever.
    fake.replies.addAll([
      (403, '{"error":"Forbidden"}'),
      _invalid, // retried handshake, now with the fresh token
    ]);
    var renewals = 0;
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'b' * 64,
      jarPathFor: (address) async => '/guest/x.jar',
      reAuthorize: () async {
        renewals++;
        return 'c' * 64;
      },
    );

    await host.start();

    expect(renewals, 1);
    expect(fake.tokens, ['b' * 64, 'c' * 64], reason: '重试必须带新 token');
    expect(host.token, 'c' * 64);
    expect(host.isRunning, isTrue);
  });

  test('a 403 retries only once, so a wrong token cannot loop', () async {
    fake.replies.addAll([
      (403, '{"error":"Forbidden"}'),
      (403, '{"error":"Forbidden"}'),
    ]);
    var renewals = 0;
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'b' * 64,
      jarPathFor: (address) async => '/guest/x.jar',
      reAuthorize: () async {
        renewals++;
        return 'c' * 64;
      },
    );

    await expectLater(
      host.start(),
      throwsA(
        isA<SourceHostException>().having(
          (e) => e.message,
          'message',
          contains('token'),
        ),
      ),
    );
    expect(renewals, 1);
    expect(fake.requests, hasLength(2), reason: '重试一次后必须放弃');
  });

  test('a 403 with nothing to re-authorize fails without retrying', () async {
    fake.replies.add((403, '{"error":"Forbidden"}'));
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'b' * 64,
      jarPathFor: (address) async => '/guest/x.jar',
      reAuthorize: () async => null,
    );

    await expectLater(
      host.start(),
      throwsA(isA<SourceHostException>()),
    );
    expect(fake.requests, hasLength(1));
  });

  test('call() sends the invoke envelope the compat host expects', () async {
    fake.replies.add(_invalid); // start()
    fake.replies.add((200, '{"result":"{\\"class\\":[]}"}'));
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'c' * 64,
      jarPathFor: (address) async => '/data/user/0/com.langhuan.tv/files/$address.jar',
    );
    await host.start();

    host.bind('src|site', jar: 'https://x/spider.jar', api: 'csp_Demo');
    final result = await host.call(
      key: 'src|site',
      path: 'https://x/spider.jar',
      method: 'home',
      ext: '{"host":"h"}',
      args: const [true],
    );

    expect(result, '{"class":[]}');
    final invoke = fake.requests.last;
    expect(invoke['method'], 'invoke');
    final args = invoke['args'] as Map<String, dynamic>;
    expect(args['jar'], '/data/user/0/com.langhuan.tv/files/https://x/spider.jar.jar');
    expect(args['key'], 'src|site');
    expect(args['api'], 'csp_Demo');
    expect(args['method'], 'home');
    expect(args['ext'], '{"host":"h"}');
    expect(args['args'], [true]);
    // Chunked requests are rejected by the host as "Invalid request size".
    expect(fake.lengths.last, isNotNull);
    expect(fake.lengths.last, greaterThan(0));
  });

  test('a changed jar under one key uses a fresh guest spider key', () async {
    fake.replies.addAll([
      _invalid, // start()
      (200, '{"result":"1"}'),
      (200, '{"result":"2"}'),
      (200, '{"result":"3"}'),
    ]);
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'c' * 64,
      jarPathFor: (address) async => '/guest/$address.jar',
    );
    await host.start();

    Future<String> guestKeyFor(String jar) async {
      host.bind('src|site', jar: jar, api: 'csp_Demo');
      await host.call(key: 'src|site', path: jar, method: 'home');
      final args = fake.requests.last['args'] as Map<String, dynamic>;
      return args['key'] as String;
    }

    // Same jar keeps the stable key (and its cookies / local store).
    final first = await guestKeyFor('https://x/a.jar');
    final same = await guestKeyFor('https://x/a.jar');
    // A new jar address must not hit the guest's cached old spider.
    final changed = await guestKeyFor('https://x/b.jar');

    expect(first, 'src|site');
    expect(same, first);
    expect(changed, isNot(first));
    expect(changed, startsWith('src|site@'));
  });

  test('a changed api under one jar also uses a fresh guest spider key',
      () async {
    fake.replies.addAll([
      _invalid, // start()
      (200, '{"result":"1"}'),
      (200, '{"result":"2"}'),
      (200, '{"result":"3"}'),
    ]);
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'c' * 64,
      jarPathFor: (address) async => '/guest/$address.jar',
    );
    await host.start();

    Future<String> guestKeyFor(String api) async {
      host.bind('src|site', jar: 'https://x/a.jar', api: api);
      await host.call(key: 'src|site', path: 'https://x/a.jar', method: 'home');
      final args = fake.requests.last['args'] as Map<String, dynamic>;
      return args['key'] as String;
    }

    final first = await guestKeyFor('csp_A');
    final same = await guestKeyFor('csp_A');
    final changed = await guestKeyFor('csp_B');

    expect(first, 'src|site');
    expect(same, first);
    expect(changed, isNot(first));
    expect(changed, startsWith('src|site@'));
  });

  test('the jar is resolved (and therefore pushed) once per address', () async {
    fake.replies.addAll([_invalid, (200, '{"result":"1"}'), (200, '{"result":"2"}')]);
    var resolves = 0;
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'd' * 64,
      jarPathFor: (address) async {
        resolves++;
        return '/guest/spider.jar';
      },
    );
    await host.start();
    host.bind('src|site', jar: 'https://x/spider.jar', api: 'csp_Demo');

    await host.call(key: 'src|site', path: '', method: 'home');
    await host.call(key: 'src|site', path: '', method: 'category');

    expect(resolves, 1);
  });

  test('concurrent calls for one address share a single resolution', () async {
    fake.replies.addAll([_invalid, (200, '{"result":"1"}'), (200, '{"result":"2"}')]);
    final gate = Completer<String>();
    var resolves = 0;
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'd' * 64,
      jarPathFor: (address) {
        resolves++;
        return gate.future;
      },
    );
    await host.start();
    host.bind('src|site', jar: 'https://x/spider.jar', api: 'csp_Demo');

    final first = host.call(key: 'src|site', path: '', method: 'home');
    final second = host.call(key: 'src|site', path: '', method: 'category');
    await Future<void>.delayed(Duration.zero);
    expect(resolves, 1, reason: '同一地址只应触发一次 stage/push');

    gate.complete('/guest/spider.jar');
    await Future.wait([first, second]);
    expect(resolves, 1);
  });

  test('a failed resolution is retried by the next call', () async {
    fake.replies.addAll([_invalid, (200, '{"result":"ok"}')]);
    var resolves = 0;
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'd' * 64,
      jarPathFor: (address) async {
        resolves++;
        if (resolves == 1) throw const SourceHostException('push failed');
        return '/guest/spider.jar';
      },
    );
    await host.start();
    host.bind('src|site', jar: 'https://x/spider.jar', api: 'csp_Demo');

    await expectLater(
      host.call(key: 'src|site', path: '', method: 'home'),
      throwsA(isA<SourceHostException>()),
    );
    final result = await host.call(key: 'src|site', path: '', method: 'home');

    expect(result, 'ok');
    expect(resolves, 2);
  });

  test('an error field becomes a SourceHostException', () async {
    fake.replies.addAll([_invalid, (200, '{"error":"java.lang.NullPointerException"}')]);
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'e' * 64,
      jarPathFor: (address) async => '/guest/spider.jar',
    );
    await host.start();
    host.bind('src|site', jar: 'https://x/spider.jar', api: 'csp_Demo');

    await expectLater(
      host.call(key: 'src|site', path: '', method: 'home'),
      throwsA(
        isA<SourceHostException>().having(
          (e) => e.message,
          'message',
          contains('NullPointerException'),
        ),
      ),
    );
  });

  test('stop() leaves the shared guest running', () async {
    fake.replies.add(_invalid);
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: 'f' * 64,
      jarPathFor: (address) async => '/guest/spider.jar',
    );
    await host.start();
    final before = fake.requests.length;

    await host.stop();

    expect(fake.requests, hasLength(before), reason: '不得向宿主发关闭指令');
    expect(host.isRunning, isFalse);
  });

  test('proxy() explains that the guest forwards its own listener', () async {
    fake.replies.add(_invalid);
    final host = RemoteJarHost(
      rpcUri: fake.uri,
      token: '0' * 64,
      jarPathFor: (address) async => '/guest/spider.jar',
    );
    await host.start();

    await expectLater(
      host.proxy(const {'do': 'jar'}),
      throwsA(isA<SourceHostException>()),
    );
  });

  test('a refused connection names the port and the entry that fixes it',
      () async {
    // "Connection refused" is what a user sees when the plugin is installed but
    // the compat environment is not running. The message has to carry the next
    // step, not just the symptom.
    final dead = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = dead.port;
    await dead.close(force: true);

    final host = RemoteJarHost(
      rpcUri: Uri.parse('http://127.0.0.1:$port/rpc'),
      token: 'a' * 64,
      jarPathFor: (address) async => '/guest/$address.jar',
    );

    await expectLater(
      host.start(),
      throwsA(
        isA<SourceHostException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('连不上兼容宿主'),
            contains('127.0.0.1:$port'),
            contains('TVBox 兼容环境'),
          ),
        ),
      ),
    );
  });
}
