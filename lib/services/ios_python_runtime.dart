import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'source_host.dart';

/// iOS 进程内 CPython 3.13 宿主。
///
/// 运行时来自 BieCuiLe 的 serious_python 资产（`Python.framework` + `python.bundle`
/// + 106 个扩展 framework），随 Runner.app 一起打包：
///   Runner.app/Frameworks/Python.framework/Python      解释器
///   Runner.app/python.bundle/                           stdlib / site-packages
///   Runner.app/pyhost/                                  LaiCuiBa 的 py_host.py + base/
///   Runner.app/Frameworks/<扩展>.framework               第三方 C 扩展（.fwork 指向）
///
/// 这里用 Dart FFI 直接调 CPython C API，不走子进程（iOS 不允许）。协议与
/// [ChaquopyPyHost] 相同：一个请求 JSON 进，一个应答 JSON 出。Python 侧桥是
/// `cjplay_py_bridge.py`：把 `py_host._handle` 的 `_reply` 改成同步捕获。
///
/// 线程模型：首次在 UI isolate（主线程）上 `Py_Initialize` 并导入桥模块，随后
/// `PyEval_SaveThread` 让出 GIL；每次请求在 `Isolate.run` 的后台线程里用
/// `PyGILState_Ensure/Release` 调 `bridge.handle(req)`，避免阻塞 UI。请求串行排队。
class IosPythonRuntime {
  IosPythonRuntime._();

  static Future<void>? _starting;
  static int _funcAddr = 0;
  static String? _libPath;
  static Future<void> _tail = Future<void>.value();
  static bool _mainHoldsGil = false;

  static String get _appDir => File(Platform.resolvedExecutable).parent.path;

  /// 安装包内是否带了 CPython 运行时资产（解释器、stdlib、pyhost）。
  static bool get available {
    if (!Platform.isIOS) return false;
    final app = _appDir;
    return File('$app/Frameworks/Python.framework/Python').existsSync() &&
        Directory('$app/python.bundle/stdlib').existsSync() &&
        File('$app/pyhost/py_host.py').existsSync();
  }

  /// 启动内嵌 CPython 与 pyhost，ping 一次返回版本；供设置页自检。
  static Future<String> selfTest() async {
    await _ensureStarted();
    final host = IosPyHost();
    await host.start();
    final version = await host.ping();
    if (version == null || version.trim().isEmpty) {
      throw const SourceHostException('内嵌 Python 宿主没有返回版本号');
    }
    return '内嵌 Python 宿主启动正常：${version.trim()}';
  }

  static Future<void> _ensureStarted() async {
    final existing = _starting;
    if (existing != null) return existing;
    final future = _start();
    _starting = future;
    try {
      await future;
    } catch (_) {
      _starting = null;
      rethrow;
    }
  }

  static DynamicLibrary _libc() {
    try {
      return DynamicLibrary.open('/usr/lib/libSystem.B.dylib');
    } on Object {
      return DynamicLibrary.process();
    }
  }

  static void _setenv(DynamicLibrary libc, String key, String value) {
    final setenv = libc.lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
        int Function(Pointer<Utf8>, Pointer<Utf8>, int)>('setenv');
    final k = key.toNativeUtf8();
    final v = value.toNativeUtf8();
    try {
      setenv(k, v, 1);
    } finally {
      malloc.free(k);
      malloc.free(v);
    }
  }

  static Future<void> _start() async {
    if (!Platform.isIOS) {
      throw const SourceHostException('IosPythonRuntime 仅用于 iOS');
    }
    final app = _appDir;
    final lib = '$app/Frameworks/Python.framework/Python';
    final home = '$app/python.bundle';
    final pyhost = '$app/pyhost';
    if (!File(lib).existsSync()) {
      throw SourceHostException('缺少内嵌 Python 运行时：$lib');
    }
    if (!Directory(home).existsSync()) {
      throw SourceHostException('缺少 python.bundle：$home');
    }
    if (!File('$pyhost/cjplay_py_bridge.py').existsSync()) {
      throw SourceHostException('缺少 pyhost 桥：$pyhost/cjplay_py_bridge.py');
    }
    _libPath = lib;
    final dylib = DynamicLibrary.open(lib);
    final libc = _libc();
    _setenv(libc, 'PYTHONHOME', home);
    _setenv(libc, 'PYTHONPATH',
        '$pyhost:$home/site-packages:$home/stdlib:$home/stdlib/lib-dynload');
    _setenv(libc, 'PYTHONDONTWRITEBYTECODE', '1');
    _setenv(libc, 'PYTHONNOUSERSITE', '1');
    _setenv(libc, 'PYTHONUNBUFFERED', '1');
    _setenv(libc, 'PYTHONIOENCODING', 'utf-8');
    _setenv(libc, 'LC_CTYPE', 'UTF-8');
    final ca = '$home/site-packages/certifi/cacert.pem';
    if (File(ca).existsSync()) {
      _setenv(libc, 'SSL_CERT_FILE', ca);
      _setenv(libc, 'REQUESTS_CA_BUNDLE', ca);
    }

    final isInit = dylib.lookupFunction<Int32 Function(), int Function()>(
        'Py_IsInitialized');
    final saveThread =
        dylib.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
            'PyEval_SaveThread');
    final errPrint =
        dylib.lookupFunction<Void Function(), void Function()>('PyErr_Print');
    if (isInit() == 0) {
      final init =
          dylib.lookupFunction<Void Function(), void Function()>('Py_Initialize');
      init();
      _mainHoldsGil = true;
    }
    if (isInit() == 0) {
      _mainHoldsGil = false;
      throw const SourceHostException('CPython 初始化失败');
    }
    String? failure;
    try {
      final importModule = dylib.lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)>('PyImport_ImportModule');
      final getAttr = dylib.lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>),
          Pointer<Void> Function(
              Pointer<Void>, Pointer<Utf8>)>('PyObject_GetAttrString');
      final decRef = dylib.lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('Py_DecRef');
      final modName = 'cjplay_py_bridge'.toNativeUtf8();
      final mod = importModule(modName);
      malloc.free(modName);
      if (mod == nullptr) {
        errPrint();
        failure = '导入 cjplay_py_bridge 失败（见 Xcode/系统日志的 Python 回溯）';
      } else {
        final attrName = 'handle'.toNativeUtf8();
        final fn = getAttr(mod, attrName);
        malloc.free(attrName);
        decRef(mod);
        if (fn == nullptr) {
          errPrint();
          failure = 'cjplay_py_bridge 模块没有 handle 函数';
        } else {
          _funcAddr = fn.address;
        }
      }
    } on Object catch (error) {
      errPrint();
      failure = '$error';
    }
    if (_mainHoldsGil) {
      saveThread();
      _mainHoldsGil = false;
    }
    if (failure != null) {
      throw SourceHostException('iOS Python 运行时启动失败：$failure');
    }
  }

  /// 发送一个行-JSON 请求，返回 `{"id":n,"ok":true,"result":...}` 形状的应答。
  ///
  /// [timeout] 作用在本次 `Isolate.run` 的应答等待上：超时即释放串行队列
  /// 门闩，避免一个卡住的 `.py` 调用（例如源里的阻塞网络请求）把后续所有
  /// Python 调用永远堵在队里；后台 isolate 等 GIL 释放后自然收尾。
  static Future<String> exec(String request, {Duration? timeout}) async {
    await _ensureStarted();
    final libPath = _libPath!;
    final funcAddr = _funcAddr;
    final previous = _tail;
    final gate = Completer<void>();
    _tail = gate.future;
    try {
      await previous;
      return await Isolate.run(
        () => _callBridgeInIsolate(libPath, funcAddr, request),
      ).timeout(timeout ?? const Duration(minutes: 2));
    } finally {
      gate.complete();
    }
  }
}

String _callBridgeInIsolate(String libPath, int funcAddr, String request) {
  final dylib = DynamicLibrary.open(libPath);
  final ensure =
      dylib.lookupFunction<Int32 Function(), int Function()>('PyGILState_Ensure');
  final release = dylib.lookupFunction<Void Function(Int32), void Function(int)>(
      'PyGILState_Release');
  final fromStr = dylib.lookupFunction<
      Pointer<Void> Function(Pointer<Utf8>),
      Pointer<Void> Function(Pointer<Utf8>)>('PyUnicode_FromString');
  final tupleNew = dylib.lookupFunction<Pointer<Void> Function(IntPtr),
      Pointer<Void> Function(int)>('PyTuple_New');
  final tupleSet = dylib.lookupFunction<
      Int32 Function(Pointer<Void>, IntPtr, Pointer<Void>),
      int Function(Pointer<Void>, int, Pointer<Void>)>('PyTuple_SetItem');
  final callObject = dylib.lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>)>('PyObject_CallObject');
  final asUtf8 = dylib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>),
      Pointer<Utf8> Function(Pointer<Void>)>('PyUnicode_AsUTF8');
  final decRef = dylib.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('Py_DecRef');
  final errPrint =
      dylib.lookupFunction<Void Function(), void Function()>('PyErr_Print');
  final gil = ensure();
  try {
    final reqPtr = request.toNativeUtf8();
    final pyReq = fromStr(reqPtr);
    malloc.free(reqPtr);
    if (pyReq == nullptr) {
      errPrint();
      return '{"ok":false,"error":"PyUnicode_FromString 失败"}';
    }
    final tuple = tupleNew(1);
    tupleSet(tuple, 0, pyReq); // steals the reference
    final result = callObject(Pointer<Void>.fromAddress(funcAddr), tuple);
    decRef(tuple);
    if (result == nullptr) {
      errPrint();
      return '{"ok":false,"error":"Python bridge 抛出了异常（见日志）"}';
    }
    final out = asUtf8(result);
    final text = out == nullptr
        ? '{"ok":false,"error":"Python bridge 返回了非字符串"}'
        : out.toDartString();
    decRef(result);
    return text;
  } finally {
    release(gil);
  }
}

/// iOS 版 [SourceHost]：请求/应答协议与 Android 的 ChaquopyPyHost 相同，
/// 执行层换成 Dart FFI 进程内 CPython（[IosPythonRuntime]）。
class IosPyHost extends SourceHost {
  IosPyHost() : super(executable: '', script: '', label: 'Python-iOS');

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
    final wait = timeout ?? callTimeout;
    final String replyJson;
    try {
      replyJson = await IosPythonRuntime.exec(request, timeout: wait);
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
    final version = await ping();
    if (version == null || version.isEmpty) {
      throw const SourceHostException('iOS Python 宿主没有应答');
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
        timeout: const Duration(seconds: 20),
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
  }
}
