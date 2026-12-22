import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/chaquopy_py_host.dart';
import 'package:lai_cui_ba/services/source_host.dart';

void main() {
  test('ChaquopyPyHost 把请求按 SourceHost 协议编码并解码应答', () async {
    final requests = <Map<String, dynamic>>[];
    final host = ChaquopyPyHost(
      exec: (request) async {
        final decoded = jsonDecode(request) as Map<String, dynamic>;
        requests.add(decoded);
        switch (decoded['op']) {
          case 'ping':
            return jsonEncode({
              'id': decoded['id'],
              'ok': true,
              'result': '3.11.9',
            });
          case 'port':
            return jsonEncode({
              'id': decoded['id'],
              'ok': true,
              'result': '',
            });
          case 'call':
            return jsonEncode({
              'id': decoded['id'],
              'ok': true,
              'result': '{"list":[]}',
            });
          default:
            throw StateError('unexpected op ${decoded['op']}');
        }
      },
    );

    await host.start(dartPort: 9978);
    expect(host.isRunning, isTrue);
    expect(requests[0]['op'], 'ping');
    expect(requests[1]['op'], 'port');
    expect(requests[1]['port'], 9978);

    final result = await host.call(
      key: 'k',
      path: '/data/src/main.py',
      method: 'home',
      args: const [true],
    );
    expect(result, '{"list":[]}');
    final call = requests.last;
    expect(call['op'], 'call');
    expect(call['args'], '[true]');
    expect(call['path'], '/data/src/main.py');

    await host.stop();
    expect(host.isRunning, isFalse);
  });

  test('ChaquopyPyHost 解析 proxy 应答（base64 + header）', () async {
    final host = ChaquopyPyHost(
      exec: (request) async {
        final decoded = jsonDecode(request) as Map<String, dynamic>;
        return jsonEncode({
          'id': decoded['id'],
          'ok': true,
          'result': {
            'status': 302,
            'mime': 'application/vnd.apple.mpegurl',
            'body': base64Encode(utf8.encode('#EXTM3U\n')),
            'headers': {'Location': 'http://127.0.0.1:9978/hls'},
          },
        });
      },
    );
    final reply = await host.proxy(const {'do': 'py'});
    expect(reply.status, 302);
    expect(reply.mime, 'application/vnd.apple.mpegurl');
    expect(utf8.decode(reply.body), '#EXTM3U\n');
    expect(reply.headers['Location'], ['http://127.0.0.1:9978/hls']);
  });

  test('ChaquopyPyHost 解析 sites 与错误应答', () async {
    final host = ChaquopyPyHost(
      exec: (request) async {
        final decoded = jsonDecode(request) as Map<String, dynamic>;
        if (decoded['op'] == 'sites') {
          return jsonEncode({
            'id': decoded['id'],
            'ok': true,
            'result': [
              {'key': 'a', 'name': 'A'},
              {'key': '', 'name': 'skip'},
            ],
          });
        }
        return jsonEncode({
          'id': decoded['id'],
          'ok': false,
          'error': 'ValueError: boom',
        });
      },
    );
    final sites = await host.sites(path: '/data/agg.py');
    expect(sites.length, 1);
    expect(sites.single.key, 'a');
    expect(sites.single.name, 'A');
    await expectLater(
      host.call(key: 'k', path: 'p', method: 'home'),
      throwsA(isA<SourceHostException>().having(
        (e) => e.message,
        'message',
        contains('ValueError: boom'),
      )),
    );
  });
}
