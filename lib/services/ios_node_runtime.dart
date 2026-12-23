import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';

import 'source_host.dart';

/// [cjplay fork] iOS 进程内 Node.js 18.20.4 宿主（nodejs-mobile 的
/// NodeMobile.framework，内嵌在 Runner.app/Frameworks）。
///
/// 与 [IosPythonRuntime] 同思路：iOS 没有子进程，Node 在专用 isolate 的线程里
/// 由 `node_start(argc, argv)` 启动（NodeMobile 整个进程生命周期只能启动一次，
/// 常驻直到 App 退出）。`Runner.app/nodehost/ios_node_bridge.js` 在同一个 Node 里
/// `require` LaiCuiBa 的 `js_site_host.js`（TVBox `.js` 站点宿主），并把 stdin/stdout
/// 行-JSON 协议换成 loopback TCP；本类轮询 `.node_rpc_port` 文件拿到端口，再逐行
/// 发请求/读应答（与桌面 JsHost / Android Node 宿主同一套 SourceHost 协议）。
class IosNodeRuntime {
  IosNodeRuntime._();

  static const String _portFileName = '.node_rpc_port';
  static int? _port;
  static String? _failure;
  static Future<void>? _starting;
  static Future<void> _tail = Future<void>.value();
  static int? _catControlPort;
  static String? _catToken;
  static String? _catError;

  /// 猫源控制口（127.0.0.1）与它的 x-token；[IosCatHost] 用它们 POST
  /// /ping、/load、/unload。Node 启动时自动分配，不管谁先触发启动。
  static int? get catControlPort => _catControlPort;
  static String? get catToken => _catToken;

  /// cat_host.js 在 Node 里 require 失败时的错误文本（不影响 `.js` 站点宿主）。
  static String? get catError => _catError;

  /// 供 [IosCatHost] 触发的首次启动（与 IosJsHost 共用同一个 Node 进程）。
  static Future<void> ensureStarted(String dataDir) => _ensureStarted(dataDir);

  /// 真启动 NodeMobile 并完成一次 `js_site_host` 的 ping，返回版本摘要。
  /// 供设置页「Node.js 启动自检」使用：不导入任何源也能确认 Node 18.20.4
  /// 宿主能否在本机启动；成功后 .js 站点与猫源复用同一个常驻 Node 进程。
  static Future<String> selfTest(String dataDir) async {
    await _ensureStarted(dataDir);
    final host = IosJsHost(dataDir);
    final reply = await host._dispatch(
      'ping',
      {},
      timeout: const Duration(seconds: 25),
    );
    final version = '${reply['result'] ?? ''}'.trim();
    if (version.isEmpty) {
      throw const SourceHostException('内嵌 Node.js 宿主没有返回版本号');
    }
    return '内嵌 Node.js 宿主启动正常：$version';
  }

  static String get _appDir => File(Platform.resolvedExecutable).parent.path;

  /// 首次调用启动 NodeMobile；后续直接复用已监听的端口。
  static Future<void> _ensureStarted(String dataDir) async {
    if (_port != null) return;
    final failed = _failure;
    if (failed != null) throw SourceHostException(failed);
    final previous = _starting;
    if (previous != null) return previous;
    final future = _start(dataDir);
    _starting = future;
    try {
      await future;
    } on Object catch (error) {
      _starting = null;
      _failure ??= '$error';
      rethrow;
    }
  }

  static Future<void> _start(String dataDir) async {
    if (!Platform.isIOS) {
      throw const SourceHostException('IosNodeRuntime 仅用于 iOS');
    }
    final app = _appDir;
    final lib = '$app/Frameworks/NodeMobile.framework/NodeMobile';
    final hostDir = '$app/nodehost';
    final bridge = '$hostDir/ios_node_bridge.js';
    if (!File(lib).existsSync()) {
      throw SourceHostException('缺少内嵌 NodeMobile：$lib');
    }
    for (final name in const [
      'ios_node_bridge.js',
      'js_site_host.js',
      'linkedom.js',
      'cat_host.js',
    ]) {
      if (!File('$hostDir/$name').existsSync()) {
        throw SourceHostException('缺少 nodehost/$name（CI 未打包 JS 宿主脚本）');
      }
    }
    final dir = Directory(dataDir);
    await dir.create(recursive: true);
    final portFile = File('$dataDir$_portFileName');
    final catErrorFile = File('${portFile.path}.cat_error');
    for (final stale in [
      portFile,
      File('${portFile.path}.error'),
      catErrorFile,
    ]) {
      if (stale.existsSync()) {
        try {
          await stale.delete();
        } on Object {
          // 清不掉旧端口文件也无妨：下面仍会校验/覆盖。
        }
      }
    }

    // 预分配猫源控制口 + 随机 token（cat_host.js 由统一入口 ios_node_bridge.js
    // 在同一个 Node 进程内 require，只启动一次 NodeMobile）。
    final catPort = await _freeLoopbackPort();
    final random = Random.secure();
    final catToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final catTmp =
        '${Directory(dataDir).parent.path}${Platform.pathSeparator}cat_tmp';
    await Directory(catTmp).create(recursive: true);
    _catControlPort = catPort;
    _catToken = catToken;
    _catError = null;

    final errors = ReceivePort();
    final firstError = Completer<String>();
    final errorSub = errors.listen((message) {
      final detail = message is List && message.isNotEmpty
          ? '${message.first}'
          : '$message';
      if (!firstError.isCompleted) firstError.complete(detail);
    });

    try {
      await Isolate.spawn(
        _nodeIsolateMain,
        <String>[
          lib,
          bridge,
          portFile.path,
          dataDir,
          '$catPort',
          catToken,
          catTmp,
        ],
        onError: errors.sendPort,
        errorsAreFatal: true,
        debugName: 'cjplay-node',
      );
    } on Object catch (error) {
      await errorSub.cancel();
      errors.close();
      throw SourceHostException('无法创建 Node isolate：$error');
    }

    final errorFile = File('${portFile.path}.error');
    final deadline = DateTime.now().add(const Duration(seconds: 45));
    while (DateTime.now().isBefore(deadline)) {
      if (firstError.isCompleted) {
        final detail = await firstError.future;
        await errorSub.cancel();
        errors.close();
        throw SourceHostException('iOS Node 宿主线程异常：$detail');
      }
      if (errorFile.existsSync()) {
        var detail = '';
        try {
          detail = errorFile.readAsStringSync().trim();
        } on Object {
          // 忽略读取失败，用通用消息。
        }
        await errorSub.cancel();
        errors.close();
        throw SourceHostException(
          'iOS Node 宿主启动报错：${detail.isEmpty ? '（详见系统日志）' : detail.split('\n').take(3).join(' | ')}',
        );
      }
      if (_catError == null && catErrorFile.existsSync()) {
        try {
          _catError = catErrorFile.readAsStringSync().trim();
        } on Object {
          // 忽略读取失败，IosCatHost 会按 /ping 超时报错。
        }
      }
      if (portFile.existsSync()) {
        final port = int.tryParse(portFile.readAsStringSync().trim());
        if (port != null && port > 0) {
          _port = port;
          if (_catError == null && catErrorFile.existsSync()) {
            try {
              _catError = catErrorFile.readAsStringSync().trim();
            } on Object {
              // 同上。
            }
          }
          await errorSub.cancel();
          errors.close();
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await errorSub.cancel();
    errors.close();
    throw const SourceHostException(
      'iOS Node 宿主启动超时（45 秒）：NodeMobile 初始化失败或残留文件阻断，详见系统日志',
    );
  }

  /// 找一个空闲的 loopback TCP 端口（先绑再关，给 cat_host 控制口用）。
  static Future<int> _freeLoopbackPort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  /// 发送一个行-JSON 请求（串行排队），返回宿主的 `{"id":…,"ok":…}` 应答。
  ///
  /// [timeout] 作用在本次请求自己的应答等待上：超时会关闭连接并释放队列
  /// 门闩，避免一个慢 `.js` 站点（或卡死的 Node 宿主）把后续所有请求堵在
  /// 队里；桥接侧 120 秒兜底同时回收宿主侧的等待槽。
  static Future<String> rpc(
    String request, {
    Duration? timeout,
  }) async {
    final port = _port;
    if (port == null) {
      throw const SourceHostException('iOS Node 宿主尚未启动');
    }
    final gate = Completer<void>();
    final previous = _tail;
    _tail = gate.future;
    try {
      await previous;
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 15),
      );
      final done = Completer<String>();
      final bytes = <int>[];
      final sub = socket.listen(
        (data) {
          bytes.addAll(data);
          final index = bytes.indexOf(10);
          if (index >= 0 && !done.isCompleted) {
            done.complete(utf8.decode(bytes.sublist(0, index)));
          }
        },
        onError: (Object error) {
          if (!done.isCompleted) {
            done.completeError(SourceHostException('Node 宿主连接错误：$error'));
          }
        },
        onDone: () {
          if (!done.isCompleted) {
            done.completeError(const SourceHostException('Node 宿主关闭了连接'));
          }
        },
        cancelOnError: true,
      );
      try {
        socket.write('$request\n');
        await socket.flush();
        return await done.future.timeout(
          timeout ?? const Duration(seconds: 60),
        );
      } finally {
        await sub.cancel();
        socket.destroy();
      }
    } finally {
      gate.complete();
    }
  }
}

/// NodeMobile 在自己的线程里进入 Node 事件循环，永不返回；因此放到独立
/// isolate，由 `node_start` 阻塞该线程。argv 字符串需连续内存（libuv 约定）。
void _nodeIsolateMain(List<String> args) {
  final library = DynamicLibrary.open(args[0]);
  final nodeStart = library.lookupFunction<
      Int32 Function(Int32, Pointer<Pointer<Uint8>>),
      int Function(int, Pointer<Pointer<Uint8>>)>('node_start');
  final strings = <String>[
    'node',
    args[1],
    args[2],
    args[3],
    args[4],
    args[5],
    args[6],
  ];
  var total = 0;
  final encoded = <List<int>>[];
  for (final s in strings) {
    final bytes = utf8.encode(s);
    encoded.add(bytes);
    total += bytes.length + 1;
  }
  final buffer = malloc<Uint8>(total);
  final view = buffer.asTypedList(total);
  final argv = calloc<Pointer<Uint8>>(strings.length + 1);
  var offset = 0;
  for (var i = 0; i < encoded.length; i++) {
    final bytes = encoded[i];
    view.setAll(offset, bytes);
    view[offset + bytes.length] = 0;
    argv[i] = Pointer<Uint8>.fromAddress(buffer.address + offset);
    offset += bytes.length + 1;
  }
  argv[strings.length] = nullptr;
  nodeStart(strings.length, argv);
  // node_start 只在 Node 事件循环退出时返回；保持 isolate 存活以免影响状态。
  while (true) {
    sleep(const Duration(minutes: 1));
  }
}

/// iOS 版 [SourceHost]：与桌面 [JsHost] / Android Node 宿主相同的行-JSON 协议
/// （ping / port / call / sites / proxy / release），执行层走嵌入的 NodeMobile。
class IosJsHost extends SourceHost {
  IosJsHost(this._dataDir)
      : super(executable: '', script: '', label: 'js-iOS');

  final String _dataDir;
  int _id = 0;
  bool _started = false;

  @override
  bool get isRunning => _started;

  /// 与桌面 `JsHost` 一致：js_site_host.js 内部单 promise 链串行执行源码函数。
  @override
  bool get serializesCalls => true;

  Future<Map<String, dynamic>> _dispatch(
    String op,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    final int id = ++_id;
    final request = jsonEncode({'id': id, 'op': op, ...body});
    await IosNodeRuntime._ensureStarted(_dataDir);
    final wait = timeout ?? callTimeout;
    final String replyJson;
    try {
      replyJson = await IosNodeRuntime.rpc(request, timeout: wait);
    } on TimeoutException {
      throw SourceHostException('源没有在 ${wait.inSeconds} 秒内回应');
    }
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
    final replyId = reply['id'];
    if (replyId != null && replyId != id) {
      throw SourceHostException(
        '$label 应答编号不匹配（期望 $id，收到 $replyId）',
      );
    }
    return reply;
  }

  @override
  Future<void> start({int dartPort = 0}) async {
    if (_started) return;
    await IosNodeRuntime._ensureStarted(_dataDir);
    final version = await ping();
    if (version == null || version.isEmpty) {
      throw const SourceHostException('iOS Node 宿主没有应答');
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
        timeout: const Duration(seconds: 25),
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
      // 与桌面宿主一致：卸载失败不向用户抛出。
    }
  }

  @override
  Future<void> stop() async {
    _started = false;
    // NodeMobile 进程内只能启动一次，宿主常驻；卸载单个源由上层 release 处理。
  }
}
