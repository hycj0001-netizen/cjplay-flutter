import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'idna_host.dart' show normalizeUriHost;
import 'source_import.dart' show appDataDirectory;

final Dio _dio = Dio(BaseOptions(
  responseType: ResponseType.bytes,
  connectTimeout: const Duration(seconds: 15),
  receiveTimeout: const Duration(seconds: 20),
));

/// 中文域名（如 `https://hb.小虎斑.site/...`）必须先转 punycode 再交给 dio，
/// 否则 Dart 会把 host 里的 `%E5...` 当成 IPv6 link-local zone id 抛
/// FormatException。复用配置拉取那条链路已有的 IDNA 规范化。
Uri coverUri(String url) => normalizeUriHost(Uri.parse(url));

Future<List<int>?> _dioFetch(String url, Map<String, String> headers) async {
  final response = await _dio.getUri<List<int>>(
    coverUri(url),
    options: Options(headers: headers),
  );
  if (response.statusCode != 200) return null;
  return response.data;
}

/// 网络海报的磁盘缓存，对应原版的 `libCachedImageData`。
///
/// 豆瓣对 Dart/Flutter 的 HTTP 客户端按「短时间请求次数」风控：单发返回 200，
/// 一旦一个页面里几十张海报同时/连续发出，就全部回 418。curl 与原生 OkHttp
/// 不受影响，这正是原版能显示、我们全灰的原因 —— 原版把每张图下载一次落到
/// 磁盘缓存，之后只读本地，永远不会在短时间内向豆瓣连发。
///
/// 所以这里做两件事，缺一不可：
///   1. 每个 URL 只下载一次并落盘，后续命中的都是本地文件；
///   2. 全局串行下载队列 + in-flight 去重，任意时刻只放一个请求出去，且同一
///      URL 的并发调用共享同一个 Future，避免同一张图被重复请求。
///
/// 只缓存成功（200 且有 body）的响应；失败不落盘，下一次仍可重试。
typedef CoverFetcher = Future<List<int>?> Function(
  String url,
  Map<String, String> headers,
);

class ImageDiskCache {
  ImageDiskCache({
    this.directoryOverride,
    CoverFetcher? fetcher,
    Duration? gapOverride,
  })  : _fetch = fetcher ?? _dioFetch,
        gap = gapOverride ?? (fetcher == null ? downloadGap : Duration.zero);

  /// 测试接缝：默认走 dio，测试可注入假下载器而不碰真实网络。
  final CoverFetcher _fetch;

  static ImageDiskCache? _instance;
  static ImageDiskCache get instance =>
      _instance ??= ImageDiskCache(fetcher: testFetcher);

  /// Widget 测试接缝：PosterArt 走全局 instance，测试注入假下载器后才不会
  /// 让真实 dio 请求留下 pending timer。
  @visibleForTesting
  static CoverFetcher? testFetcher;

  /// 测试间重置单例，让新的 fetcher/directory 接缝立即生效。
  @visibleForTesting
  static void resetForTesting() => _instance = null;

  /// 测试接缝：与 TmdbCache / ShortDramaPreloader 同一模式。
  static Directory? testDirectory;
  final Directory? directoryOverride;

  static Directory defaultDirectory() =>
      Directory(p.join(appDataDirectory().path, 'image_cache'));

  Directory get directory =>
      directoryOverride ?? testDirectory ?? defaultDirectory();

  /// 缓存键包含 URL 与请求头：同一张图带不同 Referer/UA 是不同的取法，
  /// 不能互相读到对方的缓存。
  static String keyOf(String url, Map<String, String> headers) {
    final keys = headers.keys.toList()..sort();
    final buf = StringBuffer(url);
    for (final k in keys) {
      buf.write('|$k=${headers[k]}');
    }
    return md5.convert(utf8.encode(buf.toString())).toString();
  }

  String pathOf(String url, Map<String, String> headers) =>
      p.join(directory.path, '${keyOf(url, headers)}.img');

  /// 豆瓣按短时请求次数风控 Dart 客户端：实测 dio 串行且每张间隔 ≥200ms 时
  /// 20 张里 19 张成功，无间隔连发则全 418。所以队列里每次下载后留一个间隔。
  static const downloadGap = Duration(milliseconds: 220);

  /// 测试用假下载器时不必节流，避免 widget 测试留下 220ms pending timer。
  final Duration gap;

  final Map<String, Future<File?>> _inFlight = {};
  Future<void> _tail = Future.value();

  /// 取一张图：命中磁盘直接返回文件；否则排队下载一次并落盘。
  /// 任何失败都返回 null（由调用方画占位图），不抛给 UI。
  Future<File?> get(String url, Map<String, String> headers) {
    final key = keyOf(url, headers);
    final hit = _inFlight[key];
    if (hit != null) return hit;

    final file = File(pathOf(url, headers));
    if (file.existsSync()) return Future.value(file);

    final task = _enqueue(url, headers, file);
    _inFlight[key] = task;
    task.whenComplete(() => _inFlight.remove(key));
    return task;
  }

  /// 串行下载：把这次下载接在上一次之后，保证任意时刻只有一个网络请求。
  Future<File?> _enqueue(String url, Map<String, String> headers, File file) {
    final next = _tail.then((_) => _download(url, headers, file));
    // 队列不能被一次失败打断：无论成功失败都把尾巴续上，并留出发图片间隔。
    _tail = next
        .then(
          (_) => gap == Duration.zero ? null : Future<void>.delayed(gap),
          onError: (_) {},
        )
        .then((_) {}, onError: (_) {});
    return next;
  }

  Future<File?> _download(String url, Map<String, String> headers, File file) async {
    // 排队期间可能已被另一次同键请求落盘，复查一次。
    if (file.existsSync()) return file;
    try {
      final bytes = await _fetch(url, headers);
      if (bytes == null || bytes.isEmpty) {
        debugPrint('LcbImageCache skip $url');
        return null;
      }
      if (!directory.existsSync()) {
        await directory.create(recursive: true);
      }
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } on Object catch (e) {
      debugPrint('LcbImageCache error $e $url');
      return null;
    }
  }

  /// 命中数（含内存 in-flight），供设置页显示真实缓存占用。
  ({int files, int bytes}) stats() {
    if (!directory.existsSync()) return (files: 0, bytes: 0);
    var files = 0;
    var bytes = 0;
    for (final entity in directory.listSync(recursive: false)) {
      if (entity is! File || p.extension(entity.path).toLowerCase() != '.img') {
        continue;
      }
      try {
        bytes += entity.lengthSync();
        files++;
      } on Object {
        // 文件在读取期间被删除：跳过这一份。
      }
    }
    return (files: files, bytes: bytes);
  }

  /// 清空磁盘缓存；返回清掉的文件数。内存里的 in-flight 请求不取消，它们
  /// 写回时若不复存在，下次 get 会重新下载。
  int clear() {
    final before = stats().files;
    if (!directory.existsSync()) return 0;
    for (final entity in directory.listSync(recursive: false)) {
      if (entity is File && p.extension(entity.path).toLowerCase() == '.img') {
        try {
          entity.deleteSync();
        } on Object {
          // 删不掉的这次跳过。
        }
      }
    }
    return before;
  }
}
