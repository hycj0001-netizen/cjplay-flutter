import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'source_import.dart' show appDataDirectory;

/// 磁盘缓存：TMDB 热门片单的原始响应 JSON。
///
/// 原版把它归在「清理 TMDB 缓存」——片单资料占空间，清掉后下次打开会重新
/// 刷新。这里只存 TMDB 真的答上来的那份（成功响应），失败和 401 都不落盘，
/// 所以缓存里的每一条都是接口说过的话，不是占位数据。
///
/// 键按 API Key + 类型 + 页码哈希：换 Key 或切电影/剧集都不会读串片单；
/// Key 本身不写进文件名，缓存目录里没有任何凭据。
class TmdbCache {
  TmdbCache({this.directoryOverride});

  /// 测试接缝：设置页与 TmdbService 各自创建实例，per-instance override 无法
  /// 从一处注入，所以提供静态目录覆盖（与 ShortDramaPreloader 同一模式）。
  static Directory? testDirectory;

  final Directory? directoryOverride;

  static Directory defaultDirectory() =>
      Directory(p.join(appDataDirectory().path, 'tmdb_cache'));

  Directory get directory =>
      directoryOverride ?? testDirectory ?? defaultDirectory();

  /// [language] 进键：切换资料语言后必须重新取，不能读到另一个语种的片名。
  static String keyOf(String apiKey, String kind, int page, [String language = '']) =>
      md5.convert(utf8.encode('$apiKey|$kind|$page|$language')).toString();

  String pathOf(String apiKey, String kind, int page, [String language = '']) =>
      p.join(directory.path, '${keyOf(apiKey, kind, page, language)}.json');

  /// 命中的原始响应体；没缓存或读不出来返回 null（当作未命中重新取）。
  String? read(String apiKey, String kind, int page, [String language = '']) {
    final file = File(pathOf(apiKey, kind, page, language));
    if (!file.existsSync()) return null;
    try {
      final body = file.readAsStringSync();
      return body.isEmpty ? null : body;
    } on Object {
      return null;
    }
  }

  /// 只在成功响应时调用。写失败不该让片单加载失败——缓存是加速，不是数据源。
  void write(String apiKey, String kind, int page, String body, [String language = '']) {
    if (body.isEmpty) return;
    try {
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      File(pathOf(apiKey, kind, page, language)).writeAsStringSync(body);
    } on Object {
      // 磁盘满 / 只读目录：这次不缓存，下一次仍走网络。
    }
  }

  ({int files, int bytes}) stats() {
    if (!directory.existsSync()) return (files: 0, bytes: 0);
    var files = 0;
    var bytes = 0;
    for (final entity in directory.listSync(recursive: false)) {
      if (entity is! File) continue;
      if (p.extension(entity.path).toLowerCase() != '.json') continue;
      try {
        bytes += entity.lengthSync();
        files++;
      } on Object {
        // 文件在读取期间被删除：跳过这一份。
      }
    }
    return (files: files, bytes: bytes);
  }

  /// 清空缓存目录里的 .json；保留目录本身和其他文件（例如用户的东西）。
  int clear() {
    final before = stats();
    if (!directory.existsSync()) return 0;
    for (final entity in directory.listSync(recursive: false)) {
      if (entity is File &&
          p.extension(entity.path).toLowerCase() == '.json') {
        try {
          entity.deleteSync();
        } on Object {
          // 删不掉的这次跳过，stats 会在下一次刷新时如实反映。
        }
      }
    }
    return before.files;
  }

  /// 供测试断言：缓存里有没有这一条。
  bool has(String apiKey, String kind, int page, [String language = '']) =>
      File(pathOf(apiKey, kind, page, language)).existsSync();
}
