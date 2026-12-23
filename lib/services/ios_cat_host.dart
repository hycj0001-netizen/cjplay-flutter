import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'cat_control.dart';
import 'cat_host.dart' show CatHostException;
import 'ios_node_runtime.dart';

/// [cjplay fork] iOS 猫源宿主：[CatControl] 的进程内 NodeMobile 实现。
///
/// 复用 [IosNodeRuntime] 已启动的那一次 NodeMobile（iOS 一个进程只能启动一次
/// Node）：统一入口 `nodehost/ios_node_bridge.js` 在同一 Node 里 require
/// LaiCuiBa 的 `cat_host.js`，它监听 `IosNodeRuntime.catControlPort`（127.0.0.1，
/// 带 `x-token`）提供 `/ping`、`/load`、`/unload`。本类用普通 HttpClient POST
/// 这些控制口，拿到每个猫源 fastify/HTTP 服务的端口后交给
/// [SpiderSession]/[SpiderClient] 走和桌面、Android 完全相同的 HTTP 源协议。
class IosCatHost implements CatControl {
  IosCatHost({required this.jsDataDir});

  /// 与 `ScriptRuntime` 的 jsDataDir 一致（`<dataRoot>/jssrc`）：Node 首次启动
  /// 时参数必须同一份，避免 `.js` 站点宿主与猫源宿主各自触发不同目录的启动。
  final String jsDataDir;

  bool _started = false;

  @override
  bool get isRunning => _started;

  @override
  Future<int> start({int controlPort = 0}) async {
    await IosNodeRuntime.ensureStarted(jsDataDir);
    final port = IosNodeRuntime.catControlPort;
    final token = IosNodeRuntime.catToken;
    if (port == null || token == null) {
      throw const CatHostException('iOS Node 宿主尚未分配猫源控制端口');
    }
    // cat_host.js 在 Node 里 require 后异步 listen；与桌面 CatHost 一样轮询 /ping。
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      final catError = IosNodeRuntime.catError;
      if (catError != null && catError.isNotEmpty) {
        throw CatHostException(
          '猫源宿主加载失败：${catError.split('\n').take(3).join(' | ')}',
        );
      }
      final ping = await _post('/ping', const {});
      if (ping != null && ping['ok'] == true) {
        _started = true;
        return port;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw const CatHostException(
      '猫源宿主启动超时（Node 已启动但控制口 /ping 无应答，详见系统日志）',
    );
  }

  @override
  Future<int> loadSource(String id, String dir) async {
    final reply = await _post('/load', {'id': id, 'dir': dir});
    final port = reply?['port'];
    if (port is int) return port;
    throw CatHostException('加载猫源失败：${reply?['error'] ?? '无端口回传'}');
  }

  @override
  Future<void> unloadSource(String id) async {
    await _post('/unload', {'id': id});
  }

  @override
  Future<void> stop() async {
    _started = false;
    // NodeMobile 进程内只能启动一次且常驻；单个源由上层 unloadSource/release 卸载。
  }

  Future<Map<String, dynamic>?> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final port = IosNodeRuntime.catControlPort;
    final token = IosNodeRuntime.catToken;
    if (port == null || token == null) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      // loopback 直连，别让系统代理把 127.0.0.1 劫走。
      ..findProxy = ((_) => 'DIRECT');
    // /load 要等猫源 worker 起 fastify 服务，桌面侧给 60s；这里留 90s。
    final timeout = path == '/load'
        ? const Duration(seconds: 90)
        : const Duration(seconds: 15);
    try {
      final request = await client
          .postUrl(Uri.parse('http://127.0.0.1:$port$path'))
          .timeout(const Duration(seconds: 10));
      request.headers.set('content-type', 'application/json; charset=utf-8');
      request.headers.set('x-token', token);
      // 与 CatHost._post 同样按 UTF-8 原始字节写，中文 bundle 路径才不会被
      // HttpClientRequest.write 的 Latin-1 限制打断。
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(timeout);
      final text = await utf8.decodeStream(response).timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        if (text.isNotEmpty) {
          try {
            return Map<String, dynamic>.from(jsonDecode(text) as Map);
          } on Object {
            return {'error': 'HTTP ${response.statusCode}: $text'};
          }
        }
        return {'error': 'HTTP ${response.statusCode}'};
      }
      if (text.isEmpty) return const {};
      return Map<String, dynamic>.from(jsonDecode(text) as Map);
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
