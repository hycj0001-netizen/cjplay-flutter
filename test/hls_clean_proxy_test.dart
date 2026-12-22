import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/hls_clean_proxy.dart';

void main() {
  test('非 HLS / 非法地址原样返回，不起代理', () async {
    final proxy = HlsCleanProxy.instance;
    for (final url in [
      'https://v.example.com/video.mp4',
      'https://v.example.com/no-extension',
      'not a url',
    ]) {
      expect(await proxy.wrap(url), url);
    }
  });

  test('上游非 200 时回源地址，不让 mpv 吃错误体', () async {
    // 起一个返回 403 的假上游。用原始 Socket 请求本机代理，绕开 flutter_test
    // 对 HttpClient 的 mock（它会把 127.0.0.1 请求变成空 400）。
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
    });
    addTearDown(() => upstream.close(force: true));

    final proxy = HlsCleanProxy.instance;
    final source = 'http://127.0.0.1:${upstream.port}/index.m3u8';
    final local = await proxy.wrap(source);
    expect(local, isNot(source), reason: 'HLS 应走本机代理');
    final localUri = Uri.parse(local);

    final socket = await Socket.connect(
      localUri.host,
      localUri.port,
      timeout: const Duration(seconds: 5),
    );
    addTearDown(socket.destroy);
    socket.write('GET ${localUri.path}?${localUri.query} HTTP/1.1\r\n'
        'Host: ${localUri.host}:${localUri.port}\r\n'
        'Connection: close\r\n\r\n');
    final response = await utf8
        .decoder
        .bind(socket.timeout(const Duration(seconds: 5)))
        .join();
    expect(response, contains('302'),
        reason: '上游失败应重定向回源地址，response=$response');
    expect(response.toLowerCase(), contains('location: $source'),
        reason: 'Location 必须是原始 HLS 地址');
  });
}
