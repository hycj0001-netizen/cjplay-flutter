import 'dart:convert';

import 'jni_bridge.dart';
import 'source_host.dart';

/// In-process Python host for Android.
///
/// The desktop [PyHost] drives `py_host.py` over a stdin/stdout pipe. Android
/// has no subprocess and Chaquopy's stdin is EOF, so the same request/reply
/// protocol is driven through a JNI call into `PyBridge.exec(String)` instead:
/// one JSON request in, one JSON reply out. Everything above this class —
/// [SourceHost] callers, site expansion, the local proxy — is unchanged.
///
/// [exec] is injected so the protocol can be tested on the desktop without
/// the JNI plugin; production passes [jniExec].
class ChaquopyPyHost extends SourceHost {
  ChaquopyPyHost({Future<String> Function(String request)? exec})
      : _exec = exec ?? jniExec,
        super(executable: '', script: '', label: 'Python-Chaquopy');

  final Future<String> Function(String request) _exec;
  int _id = 0;
  bool _started = false;

  @override
  bool get isRunning => _started;

  Future<Map<String, dynamic>> _dispatch(
    String op,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    final int id = ++_id;
    final request = jsonEncode({'id': id, 'op': op, ...body});
    final replyJson = await _exec(request).timeout(timeout ?? callTimeout);
    Map<String, dynamic> reply;
    try {
      final decoded = jsonDecode(replyJson);
      if (decoded is! Map) throw const FormatException('not an object');
      reply = Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw SourceHostException('$label 返回了非法应答：$replyJson');
    }
    if (reply['ok'] != true) {
      throw SourceHostException('${reply['error'] ?? '调用失败'}');
    }
    return reply;
  }

  @override
  Future<void> start({int dartPort = 0}) async {
    if (_started) return;
    final version = await ping();
    if (version == null || version.isEmpty) {
      throw const SourceHostException('Chaquopy Python 宿主没有应答');
    }
    _started = true;
    if (dartPort > 0) {
      await _dispatch('port', {'port': dartPort});
    }
  }

  @override
  Future<String?> ping() async {
    try {
      final reply = await _dispatch(
        'ping',
        {},
        timeout: const Duration(seconds: 8),
      );
      return '${reply['result'] ?? ''}';
    } on Object {
      return null;
    }
  }

  @override
  Future<String> call({
    required String key,
    required String path,
    required String method,
    String ext = '',
    List<Object?> args = const [],
    Duration? timeout,
  }) async {
    final reply = await _dispatch('call', {
      'key': key,
      'path': path,
      'ext': ext,
      'method': method,
      'args': jsonEncode(args),
    }, timeout: timeout);
    final result = reply['result'];
    return result is String ? result : (result == null ? '' : '$result');
  }

  @override
  Future<List<SourceSubSite>> sites({required String path}) async {
    final reply = await _dispatch(
      'sites',
      {'path': path},
      timeout: const Duration(seconds: 20),
    );
    final result = reply['result'];
    if (result is! List) return const [];
    return [
      for (final raw in result)
        if (raw is Map && '${raw['key'] ?? ''}'.trim().isNotEmpty)
          SourceSubSite(
            key: '${raw['key']}'.trim(),
            name: '${raw['name'] ?? raw['key']}'.trim(),
            ext: raw['ext'],
          ),
    ];
  }

  @override
  Future<SourceProxyResponse> proxy(
    Map<String, dynamic> params, {
    Duration? timeout,
  }) async {
    final reply = await _dispatch(
      'proxy',
      {'params': jsonEncode(params)},
      timeout: timeout,
    );
    final result = reply['result'];
    if (result is! Map) {
      throw const SourceHostException('代理返回了非对象结果');
    }
    return SourceProxyResponse(
      status: (result['status'] as num?)?.toInt() ?? 502,
      mime: '${result['mime'] ?? 'text/plain'}',
      body: base64Decode('${result['body'] ?? ''}'),
      headers: SourceHost.headersOf(result['headers']),
    );
  }

  @override
  Future<void> release(String key) async {
    if (!_started) return;
    try {
      await _dispatch(
        'release',
        {'key': key},
        timeout: const Duration(seconds: 8),
      );
    } on Object {
      // Same as the desktop host: a failed unload is not worth surfacing.
    }
  }

  @override
  Future<void> stop() async {
    _started = false;
  }
}

/// Calls the Java bridge on a background isolate so the synchronous JNI call
/// never blocks the UI. Only safe on Android: Windows never builds this host.
Future<String> jniExec(String request) =>
    callJniBridge('app/laicuiba/chaquo/PyBridge', request);
