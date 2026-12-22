import 'dart:convert';
import 'dart:io';

import '../models/models.dart';

/// A resource package in the exact shape BieCuiLe 1.1.9 writes.
///
/// We call this format `.lcb`; the original calls the very same JSON envelope
/// `.bcl`. Both extensions are accepted on import so packages from either
/// client work, and a package written here can be renamed to `.bcl` for the
/// original without changing a byte.
///
/// Sample exported from the original 1.1.9 Windows build:
/// ```json
/// {"app":"langhuan","version":1,"sources":[{...}],"sourcePackages":{},"exportedAt":"..."}
/// ```
/// `app` is the original's package identifier -- keeping it is what makes a
/// package written here importable there (and vice versa). The per-source field
/// names follow the original too (`userId`, `icon`, ...); our own extra fields
/// ride along under their existing names and are ignored by the original.
class SourcePackage {
  const SourcePackage._();

  /// Our own name for this format, used for the suggested save filename.
  static const defaultExtension = 'lcb';

  /// Every extension we can read: ours first, then the BieCuiLe name.
  static const extensions = ['lcb', 'bcl'];

  static const app = 'langhuan';
  static const version = 1;

  /// The bundle for one source, ready to be JSON-encoded into a package file.
  static Map<String, dynamic> bundle(
    SourceInfo source, {
    DateTime? exportedAt,
  }) =>
      <String, dynamic>{
        'app': app,
        'version': version,
        'sources': [_sourceToBcl(source)],
        'sourcePackages': <String, dynamic>{},
        'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
      };

  static String encode(SourceInfo source, {DateTime? exportedAt}) =>
      const JsonEncoder.withIndent('  ').convert(
        bundle(source, exportedAt: exportedAt),
      );

  /// Reads a `.lcb` or `.bcl` package. Throws [FormatException] on anything
  /// else, so the caller can show an honest error instead of adding nothing.
  static List<SourceInfo> decode(String text) {
    final Object? raw = jsonDecode(text);
    if (raw is! Map) {
      throw const FormatException('这不是资源包文件');
    }
    final data = Map<String, dynamic>.from(raw);
    if (data['app'] != app || data['version'] != version) {
      throw const FormatException('不是这个版本可识别的资源包');
    }
    final sources = data['sources'];
    if (sources is! List || sources.isEmpty) {
      throw const FormatException('资源包里没有资源');
    }
    return [
      for (final item in sources)
        if (item is Map)
          SourceInfo.fromJson(_sourceFromBcl(Map<String, dynamic>.from(item))),
    ];
  }

  /// Writes the package to [path], which the caller picked with a save dialog.
  /// Returns the file so the UI can show its real size.
  static Future<File> write(SourceInfo source, String path) {
    final file = File(path);
    return file
        .writeAsString(encode(source), flush: true)
        .then((_) => file);
  }

  static Map<String, dynamic> _sourceToBcl(SourceInfo source) =>
      <String, dynamic>{
        'id': source.id,
        'type': source.type,
        'name': source.name,
        'url': source.url,
        'username': source.username,
        'password': source.password,
        'token': source.token,
        'userId': source.tokenUserId,
        'latencyMs': source.latencyMs,
        'movieCount': source.movieCount,
        'showCount': source.showCount,
        'checkedAt': source.checkedAt,
        'homeSite': source.homeSite,
        'tmdbHome': false,
        'icon': source.iconId.isNotEmpty ? source.iconId : source.iconPath,
        // Fields below are ours. The original ignores unknown keys; keeping
        // them makes an export/import round trip lossless on our side.
        if (source.sites.isNotEmpty)
          'sites': source.sites.map((site) => site.toJson()).toList(),
        if (source.channelCount != 0) 'channelCount': source.channelCount,
        if (source.groupName.isNotEmpty) 'groupName': source.groupName,
        if (source.iconId.isNotEmpty) 'iconId': source.iconId,
        if (source.iconPath.isNotEmpty) 'iconPath': source.iconPath,
      };

  static Map<String, dynamic> _sourceFromBcl(Map<String, dynamic> raw) {
    final out = Map<String, dynamic>.from(raw);
    // The original calls the Emby/Jellyfin user id `userId`; ours is
    // `tokenUserId`. Read both so packages from either client work.
    out['tokenUserId'] = raw['userId'] ?? raw['tokenUserId'] ?? '';
    // `icon` is the original's single icon field. Our iconId/iconPath are more
    // specific and survive a round trip; use `icon` only as a fallback.
    out['iconId'] = raw['iconId'] ?? raw['icon'] ?? '';
    out.remove('userId');
    out.remove('tmdbHome');
    return out;
  }
}
