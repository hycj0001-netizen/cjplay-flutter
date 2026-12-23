import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'ios_jvm_runtime.dart';
import 'jar_address.dart';
import 'local_script_store.dart' show appDataDirectory;
import 'source_host.dart';

/// [cjplay fork] iOS 上的 `csp_*` JAR 站点宿主：[SourceHost] 协议 → 内嵌 JVM
/// （OpenJDK Zero + Yingxia JavaHost / InProcessHost）。
///
/// 桌面版把 jar 交给 Windows 模拟器里的 TVBox 兼容宿主；iOS 改用进程内 JVM：
///
/// * [bind] 记录 `key → (jar 地址, api=csp_xxx)`，jar/api 变了就换新的 JVM
///   session（同桌面的 guestKey 代际规则），避免旧 spider 实例继续应答。
/// * [call] 下载并校验 jar（`;md5;…`，支持 `;md5;<url>` 校验文件），再按
///   EmbeddedJarHost.request 的输入格式组装 InProcessHost 请求：
///   `session / runtime / runtimeCache / jar / cache / conversionCache / profile /
///   api / key / ext / subscription / cloudAccounts / params / deadline`。
/// * `params` 按 TvBox `Spider` 的参数名映射：home→`{}`，category→`t/pg/filters`，
///   search→`wd/pg`，detail→`ids`，player→`flag/play`，action→`spiderAction`。
///   InProcessHost 返回 `{"result":"<TVBox 响应 JSON>"}` 或 `{"error":…}`；
///   这里返回结果字符串给 `TvBoxSource`，与桌面 RemoteJarHost 同一接口。
/// * 仅当 Runner 链接了 AppleRuntime 且导出 `TVAppleRuntimeRequest` 时
///   [IosJvmRuntime.available] 为 true；`main.dart` 据此在 iOS 打开 jarAvailable
///   并把 `jar` 分给本类。原生资源未装配时维持旧提示。
class IosJarHost extends SourceHost {
  IosJarHost()
      : super(
          executable: '',
          script: '',
          label: 'jar-iOS',
          // 首次加载要现场把 DEX 转成 JVM 类（官方实测大 jar 冷启动数分钟），
  // Dart 侧超时必须覆盖首次 DEX→JVM 全量转换：实测 22MB DEX / 1202 类的
  // fat jar 在桌面 JIT JVM 上转换约 24 秒，iOS 的 OpenJDK Zero 解释执行
  // 会慢一个数量级（真机反馈常见 5–10 分钟以上）。缓存命中后仅 1–2 秒。
  // Java 侧 deadline 仍按方法类型下发（home 150s / search 60s / player 90s），
  // 转换完成后插件执行超过 deadline 仍会由宿主返回超时错误。
  callTimeout: const Duration(minutes: 20),
        );

  final Map<String, ({String jar, String api, String session})> _bindings = {};
  final Map<String, ({String jar, String api})> _issued = {};
  final Map<String, String> _origins = {};
  int _generation = 0;
  bool _started = false;

  @override
  bool get isRunning => _started;

  /// 一个 spider 的 JVM 会话一次只跑一个请求（与 RemoteJarHost 一致）。
  @override
  bool get serializesCalls => true;

  Directory get _base =>
      Directory(p.join(appDataDirectory().path, 'jarhost'));

  @override
  void bind(String key, {String jar = '', String api = ''}) {
    final previous = _issued[key];
    final String session;
    if (previous == null) {
      session = key;
    } else if (previous.jar == jar && previous.api == api) {
      session = _bindings[key]?.session ?? key;
    } else {
      session = '$key@${++_generation}';
    }
    _issued[key] = (jar: jar, api: api);
    _bindings[key] = (jar: jar, api: api, session: session);
  }

  @override
  void bindOrigin(String key, {String subscription = ''}) {
    _origins[key] = subscription.trim();
  }

  @override
  Future<void> start({int dartPort = 0}) async {
    if (_started) return;
    if (!IosJvmRuntime.available) {
      throw const SourceHostException(
        '本版没有内嵌 JVM：csp_* 的 JAR 站点需要 cjplay-all 全源版；'
        'cjplay-flutter 的 AppleRuntime 尚未装配',
      );
    }
    _started = true;
  }

  @override
  Future<String?> ping() async {
    try {
      if (!IosJvmRuntime.available) return null;
      return 'OpenJDK-Zero (embedded)';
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
    if (!_started) await start();
    final binding = _bindings[key];
    final address =
        (binding != null && binding.jar.trim().isNotEmpty) ? binding.jar : path;
    if (address.trim().isEmpty) {
      throw const SourceHostException('这个站点缺少 jar 地址，无法交给 JVM');
    }
    final api = binding?.api ?? '';
    final session = binding?.session ?? key;
    final ({String path, String digest}) jar;
    try {
      // jar 下载同样要有上限：下载卡死不能让整次调用无限挂起。JVM 侧
      // 冷转换另有 6 分钟/7 分钟超时，这里只约束下载/校验阶段。
      jar = await _ensureJar(address).timeout(const Duration(minutes: 3));
    } on TimeoutException {
      throw const SourceHostException(
        '下载 JAR 超时（3 分钟）：jar 地址无响应或被限速，请检查网络或换一个源',
      );
    }
    final params = _paramsFor(method, args);

    final base = _base.path;
    final sessionDir = Directory(p.join(base, 'sessions', _md5(session)));
    final profileKey = _md5('$address|$api|$ext');
    final profileDir = Directory(p.join(base, 'profiles', profileKey));
    final runtimeDir = Directory(p.join(base, 'runtimes', jar.digest));
    final convertedDir = Directory(p.join(base, 'converted'));
    for (final dir in [sessionDir, profileDir, runtimeDir, convertedDir]) {
      await dir.create(recursive: true);
    }

    final request = <String, Object?>{
      'session': session,
      'runtime': jar.digest,
      'runtimeCache': runtimeDir.path,
      'jar': jar.path,
      'cache': sessionDir.path,
      'conversionCache': convertedDir.path,
      'profile': p.join(profileDir.path, 'profile'),
      'api': api,
      'key': key,
      'ext': ext,
      // 真实订阅地址：Java 侧作为 HostDatabase.subscription，部分校验/插件
      // 会读取“用户当前加载的订阅地址”；拿不到时为 ''。
      'subscription': _origins[key] ?? '',
      // cloudAccounts 是可选的账号 JSON 文件路径；cjplay-flutter 没有独立账号
      // 仓库时不能传空串（Java 侧会 Path.of("")），干脆不带这个键。
      'params': params,
      'deadline': _deadlineSeconds(method),
    };
    final String response;
    try {
      response = await IosJvmRuntime.request(
        jsonEncode(request),
        timeout: timeout ?? callTimeout,
      );
    } on TimeoutException {
      throw SourceHostException(
        'JAR 源（$api）在 ${(timeout ?? callTimeout).inSeconds}s 内没有返回'
        '（首次加载可能在转换 DEX；稍后重试一次）',
      );
    }

    Map<String, dynamic> envelope;
    try {
      final decoded = jsonDecode(response);
      envelope = decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } on Object {
      final preview = response.length > 200 ? response.substring(0, 200) : response;
      throw SourceHostException('JAR 宿主返回了非法应答：$preview');
    }
    final error = envelope['error'];
    if (error != null && '$error'.trim().isNotEmpty) {
      final code = '${envelope['errorCode'] ?? ''}'.trim();
      throw SourceHostException(
        'JAR 源（$api）失败：$error${code.isEmpty ? '' : ' [$code]'}',
      );
    }
    final result = envelope['result'];
    if (result is String) return result;
    if (result == null) return '';
    try {
      return jsonEncode(result);
    } on Object {
      return '$result';
    }
  }

  @override
  Future<void> release(String key) async {
    _bindings.remove(key);
    _origins.remove(key);
    // _issued 保留：JVM 侧会话按 LRU 自动回收、没有 unload 动词，下次同一 key
    // 换 jar/api 时靠 _issued 比较换新 session 代际。
  }

  @override
  Future<SourceProxyResponse> proxy(
    Map<String, dynamic> params, {
    Duration? timeout,
  }) async {
    // 内嵌 JavaHost 的 CloudDriveBridge 在进程内自己监听 127.0.0.1:9978
    // 的 /proxy（插件返回的代理图片/播放列表地址直接指向它），无需 Dart
    // 的 LocalProxyServer 再中转；走到这里说明调用方拿错了宿主。
    throw const SourceHostException(
      '内嵌 JVM 的 /proxy 由 JavaHost 自己在 127.0.0.1:9978 提供，不经过 Dart 代理',
    );
  }

  @override
  Future<void> stop() async {
    _started = false;
    _bindings.clear();
    _issued.clear();
    _origins.clear();
    // JVM 进程内只能创建一次，常驻到 App 退出。
  }

  /// TvBox `Spider` 参数名（见 Yingxia `PluginSession.performRequest`）。
  static Map<String, String> _paramsFor(String method, List<Object?> args) {
    switch (method) {
      case 'home':
        return const {};
      case 'category':
        final t = args.isNotEmpty ? '${args[0]}' : '';
        final pg = args.length > 1 ? '${args[1]}' : '1';
        final out = <String, String>{'t': t, 'pg': pg};
        if (args.length > 3) {
          final filters = args[3];
          String text = '';
          if (filters is String) {
            text = filters.trim();
          } else if (filters is Map && filters.isNotEmpty) {
            text = jsonEncode(filters);
          }
          if (text.isNotEmpty) out['filters'] = text;
        }
        return out;
      case 'search':
        final wd = args.isNotEmpty ? '${args[0]}' : '';
        final pg = args.length > 2 ? '${args[2]}' : '1';
        return {'wd': wd, 'pg': pg};
      case 'detail':
        return {'ids': args.isNotEmpty ? '${args[0]}' : ''};
      case 'player':
      case 'play':
        final flag = args.isNotEmpty ? '${args[0]}' : '';
        final id = args.length > 1 ? '${args[1]}' : '';
        return {'flag': flag, 'play': id};
      case 'action':
        return {'spiderAction': args.isNotEmpty ? '${args[0]}' : ''};
      default:
        return const {};
    }
  }

  static int _deadlineSeconds(String method) {
    switch (method) {
      case 'player':
      case 'play':
        return 90;
      case 'search':
        return 60;
      default:
        return 150;
    }
  }

  static String _md5(String text) => md5.convert(utf8.encode(text)).toString();

  Future<({String path, String digest})> _ensureJar(String address) async {
    JarAddress parsed;
    try {
      parsed = JarAddress.parse(address);
    } on Object catch (error) {
      throw SourceHostException('JAR 地址无效：$error');
    }
    final jarsDir = Directory(p.join(_base.path, 'jars'));
    await jarsDir.create(recursive: true);

    String? declaredMd5 = parsed.md5;
    if (parsed.isRemote && declaredMd5 == null && parsed.md5Url != null) {
      final digestText = await _fetchDigest(parsed.md5Url!);
      final match = RegExp(r'[a-fA-F0-9]{32}').firstMatch(digestText);
      if (match == null) {
        throw SourceHostException('JAR 校验文件里没有 md5：${parsed.md5Url}');
      }
      declaredMd5 = match.group(0)!.toLowerCase();
    }

    if (parsed.isRemote) {
      final path = Uri.tryParse(parsed.location)?.path ?? parsed.location;
      var ext = p.extension(path);
      if (ext.isEmpty || ext.length > 8) ext = '.jar';
      final target = File(p.join(jarsDir.path, '${_md5(parsed.location)}$ext'));
      List<int>? bytes;
      if (await target.exists()) {
        final existing = await target.readAsBytes();
        if (declaredMd5 == null ||
            md5.convert(existing).toString() == declaredMd5.toLowerCase()) {
          bytes = existing;
        }
      }
      if (bytes == null) {
        final data = await _download(parsed.location);
        if (declaredMd5 != null) {
          final actual = md5.convert(data).toString();
          if (actual != declaredMd5.toLowerCase()) {
            throw SourceHostException(
              'JAR 校验失败：期望 $declaredMd5，实际 $actual',
            );
          }
        }
        await target.writeAsBytes(data, flush: true);
        bytes = data;
      }
      return (path: target.path, digest: md5.convert(bytes).toString());
    }

    final local = File(parsed.localPath);
    if (!await local.exists()) {
      throw SourceHostException('JAR 文件不存在：${parsed.localPath}');
    }
    final bytes = await local.readAsBytes();
    final digest = md5.convert(bytes).toString();
    if (declaredMd5 != null && digest != declaredMd5.toLowerCase()) {
      throw SourceHostException(
        '本地 JAR 的 md5 不匹配：期望 $declaredMd5，实际 $digest',
      );
    }
    return (path: local.path, digest: digest);
  }

  Future<String> _fetchDigest(String url) async {
    final data = await _download(url, maxBytes: 64 * 1024);
    return utf8.decode(data, allowMalformed: true);
  }

  Future<List<int>> _download(String url, {int maxBytes = 48 * 1024 * 1024}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 30)
      ..userAgent = 'okhttp/4.12.0';
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 25));
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw SourceHostException('下载 JAR 失败：HTTP ${response.statusCode}');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        builder.add(chunk);
        if (builder.length > maxBytes) {
          throw SourceHostException('JAR 文件过大（超过 ${maxBytes ~/ (1024 * 1024)}MB）');
        }
      }
      return builder.takeBytes();
    } on SourceHostException {
      rethrow;
    } on TimeoutException {
      throw const SourceHostException('下载 JAR 超时：服务器长时间没有响应');
    } on Object catch (error) {
      throw SourceHostException('下载 JAR 失败：$error');
    } finally {
      client.close(force: true);
    }
  }
}
