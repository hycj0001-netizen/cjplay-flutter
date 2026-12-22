import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'source_host.dart';

/// Drives a jar-backed TVBox spider that lives in a **separate Android guest**.
///
/// The desktop build has no `DexClassLoader`, so `csp_*` sites have nowhere to
/// run. A TVBox compat host installed in an emulator does have one, and it
/// answers a tiny HTTP RPC:
///
/// ```
/// POST /rpc
/// x-host-token: <64 hex>
/// content-type: application/json
///
/// {"method":"invoke","args":{"jar":"<guest path>","key":"…","api":"csp_…",
///                            "ext":"…","method":"home","args":[true]}}
/// ```
///
/// Success comes back as `{"result":"<json string>"}`, failure as
/// `{"error":"…"}`. `invoke` is the only accepted method — every other name is
/// answered with `400 {"error":"Invalid Android host request"}` — which doubles
/// as a cheap liveness probe that still exercises authentication.
///
/// Two things are deliberately *not* this class's business:
///
/// * **The guest process.** We attach to a host somebody else started; [stop]
///   never kills it, because the same host may be serving another client.
/// * **Proxy traffic.** A source's `proxyUrl()` points at the guest's own
///   `9978`, and that port is forwarded to the same number on the host, so a
///   play address works verbatim. [proxy] therefore only reports why it is not
///   used instead of pretending to serve bytes.
class RemoteJarHost extends SourceHost {
  RemoteJarHost({
    required this.rpcUri,
    required String token,
    required this.jarPathFor,
    this.reAuthorize,
    HttpClient Function()? clientFactory,
    super.callTimeout = const Duration(seconds: 25),
  }) :
       // 参数名对外是 `token`，字段是私有的：它是自愈时会被改写的可变状态，
       // 不能让调用方以为传进来就固定不变。
       // ignore: prefer_initializing_formals
       _token = token,
       _clientFactory = clientFactory ?? HttpClient.new,
       super(executable: '', script: '', label: 'jar 远程宿主');

  /// `http://127.0.0.1:<forwarded>/rpc`.
  final Uri rpcUri;

  /// The 64-hex secret the host was started with (`desktop_host_token`).
  ///
  /// Mutable on purpose: the token is not persisted anywhere, so the client and
  /// the guest can drift apart (a hot restart mints a new one while the guest
  /// still honours the previous `am start`). [reAuthorize] is how that gets
  /// healed in place instead of failing every call with 403.
  String get token => _token;
  String _token;

  /// Called once when the host answers `403 Forbidden`, returning the token to
  /// retry with — or null when re-authorizing is not possible/desirable.
  ///
  /// Only the **owned** guest may supply this: re-delivering a token overwrites
  /// whatever the running host honours, so doing it to a guest somebody else
  /// started would kick that other client out.
  final Future<String?> Function()? reAuthorize;

  /// Turns the config's jar address into a path **inside the guest**, doing the
  /// download and push on first use. Cached per address: the same jar is bound
  /// once per source and a push is expensive.
  final Future<String> Function(String address) jarPathFor;

  final HttpClient Function() _clientFactory;

  final Map<String, ({String jar, String api})> _bindings = {};

  /// Guest-side spider key per Dart key. The guest caches a spider instance
  /// per key and exposes no unload verb, so a new jar **or a new spider class
  /// (`api`)** under the same key must be presented under a fresh guest key or
  /// the old spider would keep answering for the rest of the guest process's
  /// life.
  final Map<String, ({String jar, String api, String guestKey})> _issued = {};
  int _keyGeneration = 0;

  final Map<String, String> _guestPaths = {};

  /// Guest-path resolutions currently running. Concurrent calls for one
  /// address join the same push instead of each staging it again.
  final Map<String, Future<String>> _guestPathInflight = {};

  bool _started = false;
  String? _lastError;

  /// Why the last [ping] failed: a wrong token and a dead emulator must not
  /// collapse into one message.
  String? get lastError => _lastError;

  @override
  bool get isRunning => _started;

  /// The guest answers jar calls off the main looper; treat it as serial so
  /// category fetches go through one RPC at a time and each call's budget
  /// covers its own network work instead of waiting behind four others.
  @override
  bool get serializesCalls => true;

  @override
  void bind(String key, {String jar = '', String api = ''}) {
    final previous = _issued[key];
    final String guestKey;
    if (previous == null) {
      guestKey = key;
    } else if (previous.jar == jar && previous.api == api) {
      guestKey = previous.guestKey;
    } else {
      guestKey = '$key@${++_keyGeneration}';
    }
    _issued[key] = (jar: jar, api: api, guestKey: guestKey);
    _bindings[key] = (jar: jar, api: api);
  }

  @override
  Future<void> start({int dartPort = 0}) async {
    if (_started) return;
    // `dartPort` is ignored on purpose: the source's `proxyUrl()` must point at
    // the guest's own listener, not at this process.
    await _handshake();
    _started = true;
  }

  @override
  Future<String?> ping() async {
    try {
      await _handshake();
      return 'tvbox-host';
    } on Object catch (e) {
      _lastError = '$e';
      return null;
    }
  }

  /// Proves three things at once: the port is open, the token is accepted, and
  /// the server speaks the compat protocol. A rejected method is the *good*
  /// answer here — it means authentication already passed.
  Future<void> _handshake() async {
    _lastError = null;
    final reply = await _post({'method': 'ping'}, timeout: const Duration(seconds: 8));
    if (reply != null) {
      throw const SourceHostException(
        '兼容宿主接受了未知方法，协议可能已变更',
      );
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
    final binding = _bindings[key];
    final address = (binding?.jar ?? '').trim().isNotEmpty
        ? binding!.jar
        : path;
    if (address.trim().isEmpty) {
      throw const SourceHostException('这个站点缺少 jar 地址，无法交给兼容宿主');
    }
    final guestPath = await _guestPathOf(address);
    final guestKey = _issued[key]?.guestKey ?? key;

    final reply = await _post({
      'method': 'invoke',
      'args': {
        'jar': guestPath,
        'key': guestKey,
        'api': binding?.api ?? '',
        'ext': ext,
        'method': method,
        'args': args,
      },
    }, timeout: timeout);
    final result = reply?['result'];
    return result is String ? result : (result == null ? '' : '$result');
  }

  /// Resolves (and pushes, via [jarPathFor]) one address at most once per
  /// process. The cache is filled only after a successful push; a failed
  /// resolution is forgotten so the next call retries.
  Future<String> _guestPathOf(String address) {
    final cached = _guestPaths[address];
    if (cached != null) return Future<String>.value(cached);
    final pending = _guestPathInflight[address];
    if (pending != null) return pending;

    late final Future<String> future;
    future = jarPathFor(address).then((path) {
      _guestPaths[address] = path;
      return path;
    }).whenComplete(() {
      if (identical(_guestPathInflight[address], future)) {
        _guestPathInflight.remove(address);
      }
    });
    _guestPathInflight[address] = future;
    return future;
  }

  @override
  Future<SourceProxyResponse> proxy(
    Map<String, dynamic> params, {
    Duration? timeout,
  }) async {
    // See the class comment: the guest forwards its own 9978, so proxy URLs are
    // reachable without coming back through this process. Answering here would
    // mean duplicating a listener for no gain.
    throw const SourceHostException(
      '远程 jar 宿主的代理地址直连兼容环境，不需要本地中转',
    );
  }

  @override
  Future<void> release(String key) async {
    _bindings.remove(key);
    // The host keeps its own spider cache; there is no unload verb. _issued
    // keeps the last jar for this key so a later bind of a different jar gets
    // a fresh guest key instead of hitting that cache.
  }

  @override
  Future<void> stop() async {
    _started = false;
    _bindings.clear();
    _issued.clear();
    // Intentionally no request: the guest belongs to whoever started it.
  }

  /// Sends one RPC call.
  ///
  /// Returns the decoded body, or **null** for the `400 Invalid …` answer that
  /// [_handshake] treats as success. Throws on every other failure so callers
  /// never have to distinguish "host said no" from "host is gone".
  Future<Map<String, dynamic>?> _post(
    Map<String, dynamic> body, {
    Duration? timeout,
    bool allowReauth = true,
  }) async {
    final client = _clientFactory();
    try {
      final request = await client
          .postUrl(rpcUri)
          .timeout(timeout ?? callTimeout);
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      request.headers.set('x-host-token', _token);
      // The host measures the body and answers `400 Invalid request size` when
      // it cannot: Dart would otherwise stream it chunked, with no length at
      // all. Setting it also keeps the request byte-for-byte like the one the
      // reference client sends.
      final payload = utf8.encode(jsonEncode(body));
      request.contentLength = payload.length;
      request.add(payload);

      final response = await request
          .close()
          .timeout(timeout ?? callTimeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout ?? callTimeout);

      if (response.statusCode == HttpStatus.forbidden) {
        // The guest only honours the token of the last `am start`, and ours
        // lives in memory only, so a client restart silently invalidates it.
        // Re-deliver once and redo the request with the same body — a stale
        // token is a client-side bookkeeping problem, not a reason to make the
        // user restart the whole compat environment.
        final renew = allowReauth ? reAuthorize : null;
        if (renew != null) {
          final fresh = await renew();
          if (fresh != null && fresh.isNotEmpty) {
            _token = fresh;
            client.close(force: true);
            return _post(body, timeout: timeout, allowReauth: false);
          }
        }
        throw const SourceHostException(
          '兼容宿主拒绝请求：token 与宿主当前的不一致（宿主只认最后一次启动时传入的那个）',
        );
      }
      if (response.statusCode == HttpStatus.badRequest &&
          text.contains('Invalid Android host request')) {
        return null;
      }
      if (response.statusCode != HttpStatus.ok) {
        throw SourceHostException(
          '兼容宿主返回 ${response.statusCode}：${_snippet(text)}',
        );
      }

      Map<String, dynamic> reply;
      try {
        final decoded = jsonDecode(text);
        if (decoded is! Map) throw const FormatException('not an object');
        reply = Map<String, dynamic>.from(decoded);
      } on FormatException {
        throw SourceHostException('兼容宿主返回了非法应答：${_snippet(text)}');
      }
      final error = reply['error'];
      if (error != null && '$error'.trim().isNotEmpty) {
        throw SourceHostException('$error');
      }
      return reply;
    } on TimeoutException {
      throw SourceHostException(
        '兼容宿主没有在 ${(timeout ?? callTimeout).inSeconds} 秒内回应',
      );
    } on SocketException catch (e) {
      // "Connection refused" is the normal shape of "the compat environment is
      // installed but not running". Naming the entry that fixes it is the
      // difference between a dead end and a next step.
      throw SourceHostException(
        '连不上兼容宿主（127.0.0.1:${rpcUri.port}）：${e.message}。'
        '请先到「设置 → TVBox 兼容环境」确认插件已安装并已启动',
      );
    } finally {
      client.close(force: true);
    }
  }

  static String _snippet(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 160 ? flat : '${flat.substring(0, 160)}…';
  }
}
