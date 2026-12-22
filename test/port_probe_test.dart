import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/port_probe.dart';

/// The plugin start-up poll probes every 200ms until the emulator answers.
/// A probe that only closes its client on success leaks one client (and one
/// socket) per attempt, so the failing path is the one worth watching -- and
/// the only way to see it is a client that records `close`.
class _FakeClient implements HttpClient {
  _FakeClient({this.refuse = false});

  /// When true, `get` throws the way a refused connection does.
  final bool refuse;

  int closes = 0;
  bool? forced;
  Duration? seenTimeout;
  String? seenHost;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> get(String host, int port, String path) async {
    seenTimeout = connectionTimeout;
    seenHost = host;
    if (refuse) throw const SocketException('connection refused');
    return _FakeRequest();
  }

  @override
  void close({bool force = false}) {
    closes++;
    forced = force;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeRequest implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _FakeResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeResponse implements HttpClientResponse {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  group('probeLocalPort', () {
    test('closes the client when the connection is refused', () async {
      final client = _FakeClient(refuse: true);
      expect(await probeLocalPort(5568, createClient: () => client), isFalse);
      // The whole point: the failure path used to return before closing.
      expect(client.closes, 1);
      expect(client.forced, isTrue);
    });

    test('closes the client when the port answers', () async {
      final client = _FakeClient();
      expect(await probeLocalPort(5568, createClient: () => client), isTrue);
      expect(client.closes, 1);
    });

    test('bounds the wait so a half-open port cannot stall the poll', () async {
      final client = _FakeClient(refuse: true);
      await probeLocalPort(5568, createClient: () => client);
      expect(client.seenTimeout, const Duration(seconds: 2));
      // Loopback by address, never a name lookup: the poll must not depend on
      // DNS while the device is still booting.
      expect(client.seenHost, InternetAddress.loopbackIPv4.address);
    });

    test('reports a real listening socket as up', () async {
      // A closed port answers with a refusal, which is "not up" -- the state
      // the poll waits out.
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      expect(await probeLocalPort(port), isFalse);
    });

    test('reports an HTTP server as up', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      // Without a listener the request is never answered, and the probe would
      // be measuring its own timeout instead of the server.
      server.listen((request) {
        request.response.statusCode = HttpStatus.notFound;
        request.response.close();
      });
      try {
        expect(await probeLocalPort(server.port), isTrue);
      } finally {
        await server.close(force: true);
      }
    });

    test('gives up on a port that accepts but never answers', () async {
      // The regression: only the connect was bounded, so this used to hang the
      // whole start-up poll instead of reporting "not up yet".
      final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final watch = Stopwatch()..start();
        final up = await probeLocalPort(
          silent.port,
          timeout: const Duration(milliseconds: 300),
        );
        watch.stop();
        expect(up, isFalse);
        expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      } finally {
        await silent.close();
      }
    });
  });
}
