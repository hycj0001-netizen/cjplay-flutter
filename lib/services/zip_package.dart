import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'cat_bundle.dart' show parseCatSites;
import 'site_parser.dart';

/// One config document found inside a local ZIP resource package.
///
/// 原版「选择要导入的配置」把包里每份含站点的 json 列成一行：`tvbox · tvbox`
/// 是「顶层文件夹 · 文件名」，`tvbox/tvbox.json` 是包内路径。依赖文件（jar、
/// lib/ 下的脚本和数据 json）不算配置，但它们必须随配置一起解压保存。
class ZipConfigEntry {
  const ZipConfigEntry({
    required this.path,
    required this.label,
    required this.siteCount,
    required this.spider,
    required this.lives,
  });

  /// Path inside the archive, with forward slashes, e.g. `tvbox/tvbox.json`.
  final String path;

  /// Display name for the picker row, e.g. `tvbox · tvbox`.
  final String label;

  final int siteCount;

  /// The config's raw top-level `spider` address, kept for import.
  final String spider;

  /// Live playlists declared alongside the sites, split into sources at import.
  final List<LiveEntry> lives;
}

/// Read-only inspection of a ZIP, used to populate the selection dialog.
class ZipScanResult {
  const ZipScanResult({
    required this.configs,
    required this.totalFiles,
    required this.dependencyCount,
    this.error,
  });

  final List<ZipConfigEntry> configs;
  final int totalFiles;

  /// Files that are not configs (jar / lib scripts / data json / images).
  final int dependencyCount;
  final String? error;

  bool get ok => error == null;
}

/// The package name shown in the dialog's folder chip: the ZIP's file name
/// without its extension (`小虎斑_20261208.zip` → `小虎斑_20261208`).
String zipPackageName(String zipPath) {
  final base = p.basename(zipPath);
  // 市场下载的 zip 名字来自 URL path（可能是 %E5%B0%8F... 形式），显示前还原。
  final decoded = _decodeFileName(base);
  final dot = decoded.lastIndexOf('.');
  return dot <= 0 ? decoded : decoded.substring(0, dot);
}

String _decodeFileName(String name) {
  try {
    return Uri.decodeComponent(name);
  } on Object {
    return name;
  }
}

/// Opens [zipPath] read-only and reports the configs a user could import.
///
/// A json counts as a config only when [parseConfig] finds sites in it, which
/// naturally excludes the `lib/*.json` data files (they have no `sites` key).
/// Nothing is written to disk here -- extraction happens only after selection.
Future<ZipScanResult> scanZipConfigs(String zipPath) async {
  final file = File(zipPath);
  if (!file.existsSync()) {
    return ZipScanResult(
      configs: const [],
      totalFiles: 0,
      dependencyCount: 0,
      error: '压缩包不存在：$zipPath',
    );
  }

  // Streamed like the import itself: the scan runs on every package the user
  // opens, and reading a few hundred megabytes of jars and covers into RAM
  // just to list a handful of json configs is what made big packs crash. The
  // handle is closed on every path out -- Windows keeps a locked ZIP
  // unreplaceable until it is released.
  final input = InputFileStream(zipPath);
  try {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } on Object {
      return ZipScanResult(
        configs: const [],
        totalFiles: 0,
        dependencyCount: 0,
        error: '不是有效的 ZIP：${p.basename(zipPath)}',
      );
    }

    final configs = <ZipConfigEntry>[];
    // All names first: a bundle's `index.config.js` may appear after its
    // `index.js` in the archive, and both have to count as one source.
    final names = <String>{
      for (final entry in archive)
        if (entry.isFile) entry.name.replaceAll('\\', '/').toLowerCase(),
    };
    var total = 0;
    for (final entry in archive) {
      if (!entry.isFile) continue;
      total++;
      final name = entry.name.replaceAll('\\', '/');
      final lower = name.toLowerCase();

      if (lower.endsWith('/index.js') || lower == 'index.js') {
        final dir = lower.substring(0, lower.length - 'index.js'.length);
        if (names.contains('${dir}index.config.js')) {
          final sites = parseCatSites(_decode(entry.content));
          if (sites.isNotEmpty) {
            configs.add(
              ZipConfigEntry(
                path: name,
                label: _catLabel(name),
                siteCount: sites.length,
                spider: '',
                lives: const [],
              ),
            );
            continue;
          }
        }
      }

      if (!lower.endsWith('.json')) continue;
      // Strip a possible UTF-8 BOM before decoding, matching importPaths.
      final text = _decode(entry.content);
      final parsed = parseConfig(text);
      if (!parsed.ok || parsed.sites.isEmpty) continue;
      configs.add(
        ZipConfigEntry(
          path: name,
          label: _configLabel(name),
          siteCount: parsed.sites.length,
          spider: parsed.spider,
          lives: parsed.lives,
        ),
      );
    }

    if (configs.isEmpty) {
      return ZipScanResult(
        configs: const [],
        totalFiles: total,
        dependencyCount: total,
        error: '包里没有找到可导入的配置（含站点的 json）',
      );
    }
    return ZipScanResult(
      configs: configs,
      totalFiles: total,
      dependencyCount: total - configs.length,
    );
  } finally {
    input.close();
  }
}

/// Renders `tvbox/tvbox.json` as `tvbox · tvbox`: the first path segment is
/// the folder, the file stem the name, exactly like the original's row title.
String _configLabel(String path) {
  final segments = path.split('/')..removeWhere((s) => s.isEmpty);
  if (segments.isEmpty) return path;
  final file = segments.removeLast();
  final dot = file.lastIndexOf('.');
  final stem = dot <= 0 ? file : file.substring(0, dot);
  final folder = segments.isEmpty ? '' : segments.first;
  return folder.isEmpty ? stem : '$folder · $stem';
}

/// Renders two bundles in one ZIP as distinct rows:
/// `猫源/甲/index.js` → `猫源 · 甲`.
///
/// The row already prints the full archive path underneath, so spelling the
/// whole path out here only produced `猫源 · 猫源/甲`. This is the bundle's own
/// directory name -- the same string the import uses to name the source, so the
/// picker row and the card it produces read alike.
String _catLabel(String path) {
  final segments = path.split('/')..removeWhere((s) => s.isEmpty);
  if (segments.length < 2) return '猫源';
  return '猫源 · ${segments[segments.length - 2]}';
}

String _decode(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}
