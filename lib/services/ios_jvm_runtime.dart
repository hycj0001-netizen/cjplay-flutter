import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'source_host.dart';

/// [cjplay fork] 内嵌 OpenJDK Zero（AppleRuntime，来自 GPL-3.0 的 Yingxia 运行时）
/// 的 Dart FFI 桥。
///
/// 原生侧导出（见 Yingxia `Runtime/AppleRuntime/Native/AppleRuntime.m`）：
///
///   char *TVAppleRuntimeRequest(const char *resourcePath, const char *requestJSON);
///
/// 第一个参数是 App 资源根（`Runner.app`，下面要有 `JavaHost/` 与 `lib/`），
/// 第二个参数是 InProcessHost 请求 JSON；返回 malloc 的应答 JSON 字符串，调用方
/// free。第一次调用会在进程内 `JNI_CreateJavaVM`（OpenJDK Zero 静态库），随后
/// 加载 JavaHost（DEX→JVM 转换、Android API 兼容、CatVod Spider 宿主）。
///
/// JVM 启动与 DEX 转换可能耗时几十秒到数分钟，而且 `JNI_CreateJavaVM` 一次只能
/// 初始化一个 JVM。因此请求放 `Isolate.run` 的后台线程并串行排队，UI 线程不被
/// 阻塞（JVM 初始化后每个线程由 AppleRuntime.m attach/detach）。
class IosJvmRuntime {
  IosJvmRuntime._();

  static Future<void> _tail = Future<void>.value();
  static bool? _available;

  /// Flutter 可执行文件所在目录 = `Runner.app`，即 AppleRuntime 的 resourcePath。
  static String get resourcePath => File(Platform.resolvedExecutable).parent.path;

  /// 只查符号，不启动 JVM。iOS 安装包里 Runner 链接了 `libTVAppleRuntime.a`
  /// 并且以 `-Wl,-export_dynamic` 导出时返回 true；尚未装配原生运行时的构建
  /// 返回 false，主程序据此维持旧的「本版不含 jar 运行时」提示。
  static bool get available {
    final cached = _available;
    if (cached != null) return cached;
    if (!Platform.isIOS) {
      _available = false;
      return false;
    }
    try {
      final process = DynamicLibrary.process();
      process.lookupFunction<
        Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>),
        Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)
      >('TVAppleRuntimeRequest');
      _available = true;
    } on Object {
      _available = false;
    }
    return _available!;
  }

  /// 资源是否齐全：Runner.app/JavaHost/host.jar、Runner.app/lib/lib/modules
  /// （jimage；AppleRuntime 的 java.home 是 Runner.app/lib，故 modules 在
  /// lib/lib/modules）与 Runner.app/lib/lib/security/cacerts（随 jlink 映像的
  /// 安全库放在 lib/lib/ 下）。CI 把归档里的 Resources/JavaHost 与
  /// Resources/lib 原样放进 Runner.app/。
  static bool get assetsPresent {
    final root = resourcePath;
    return File('$root/JavaHost/host.jar').existsSync() &&
        Directory('$root/JavaHost/lib').existsSync() &&
        File('$root/lib/lib/modules').existsSync() &&
        File('$root/lib/lib/security/cacerts').existsSync();
  }

  /// 发一个 InProcessHost 请求 JSON，返回 AppleRuntime 的应答 JSON 字符串。
  /// 串行排队；`Isolate.run` 中通过 `DynamicLibrary.process()` 取导出符号。
  /// [timeout] 到点即抛 [TimeoutException] 并释放队列门闩，避免一个卡死的
  /// 原生请求（spider 不配合截止时间时）把后续所有 JAR 调用永远堵在队里；
  /// 后台 isolate 线程由 AppleRuntime 的 deadline/GIL 状态自行收尾。
  static Future<String> request(
    String requestJson, {
    Duration? timeout,
  }) async {
    if (!Platform.isIOS) {
      throw const SourceHostException('IosJvmRuntime 仅用于 iOS');
    }
    if (!available) {
      throw const SourceHostException(
        '本版安装包没有链接内嵌 JVM（cjplay-flutter 的 AppleRuntime 尚未装配）',
      );
    }
    if (!assetsPresent) {
      throw const SourceHostException(
        '缺少内嵌 JVM 资源：Runner.app/JavaHost 或 Runner.app/lib（lib/lib/modules、lib/lib/security/cacerts）不完整',
      );
    }
    final root = resourcePath;
    final gate = Completer<void>();
    final previous = _tail;
    _tail = gate.future;
    try {
      await previous;
      return await Isolate.run(
        () => _jvmRequestInIsolate(root, requestJson),
      ).timeout(timeout ?? const Duration(minutes: 7));
    } finally {
      gate.complete();
    }
  }

  /// 真启动一次内嵌 JVM（`InProcessHost` 的 `trim` 命令，不需要插件或 JAR），
  /// 返回可读摘要；失败抛 [SourceHostException]。设置页「JVM 启动自检」用它
  /// 在不打开任何 JAR 源的情况下验证本机 OpenJDK Zero + JavaHost 能否启动。
  static Future<String> selfTest({
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final response = await request('{"command":"trim"}', timeout: timeout);
    Map<String, dynamic> envelope;
    try {
      final decoded = jsonDecode(response);
      envelope = decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } on FormatException {
      final preview = response.length > 200
          ? response.substring(0, 200)
          : response;
      throw SourceHostException('JVM 自检返回异常：$preview');
    }
    final error = envelope['error'];
    if (error != null && '$error'.trim().isNotEmpty) {
      throw SourceHostException('JVM 启动失败：$error');
    }
    final result = envelope['result'];
    if (result == null) {
      final preview = response.length > 200
          ? response.substring(0, 200)
          : response;
      throw SourceHostException('JVM 自检没有返回结果：$preview');
    }
    final summary = '$result'.trim();
    return summary.isEmpty ? '内嵌 JVM 启动正常' : '内嵌 JVM 启动正常：$summary';
  }
}

/// 后台 isolate 线程里调 `TVAppleRuntimeRequest`；返回值由 malloc 分配，用 libc
/// `free`（package:ffi 的 malloc.free 走同一个 libc）释放。空指针/异常折成协议内
/// 的 error JSON，供上层统一报错。
String _jvmRequestInIsolate(String resourcePath, String requestJson) {
  final process = DynamicLibrary.process();
  final request = process.lookupFunction<
    Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>),
    Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)
  >('TVAppleRuntimeRequest');
  final rootPtr = resourcePath.toNativeUtf8();
  late final Pointer<Utf8> jsonPtr;
  try {
    jsonPtr = requestJson.toNativeUtf8();
  } on Object {
    malloc.free(rootPtr);
    rethrow;
  }
  Pointer<Utf8> outPtr = nullptr;
  try {
    outPtr = request(rootPtr, jsonPtr);
    if (outPtr == nullptr) {
      return '{"error":"内嵌 JVM 没有返回应答（原生桥返回空指针）","errorCode":"embedded_request"}';
    }
    return outPtr.toDartString();
  } finally {
    if (outPtr != nullptr) {
      malloc.free(outPtr.cast<Void>());
    }
    malloc.free(jsonPtr);
    malloc.free(rootPtr);
  }
}
