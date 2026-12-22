import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/app_info.dart';
import 'store.dart';

/// One exported bundle sitting on disk.
class BackupFile {
  const BackupFile({
    required this.path,
    required this.modified,
    required this.bytes,
  });

  final String path;
  final DateTime modified;
  final int bytes;

  String get name => path.split(Platform.pathSeparator).last;

  /// `2.4 KB` / `860 B` -- the unit the original uses in 数据与存储.
  String get sizeLabel {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }
}

/// One expandable entry inside a backup category.
///
/// The original 1.1.9 lets a user open a category and untick a single source,
/// favourite, episode, component repo or the appearance settings. [key] is the
/// stable id used in the export filter; [bytes] is the size of the exact JSON
/// that would be written, so the row never shows an invented number.
@immutable
class BackupItem {
  const BackupItem({
    required this.key,
    required this.category,
    required this.title,
    required this.bytes,
    this.detail = '',
  });

  /// `category:id` -- one key across the whole page, safe to put in a Set.
  final String key;
  final String category;
  final String title;
  final String detail;
  final int bytes;

  String get sizeLabel {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Local backup and restore.
///
/// The original's 备份与恢复 writes the whole local dataset to a file and reads
/// it back. Nothing leaves the machine, which is why the format is simply the
/// store's own JSON under a small envelope: restoring is "decode, replace every
/// list, persist once".
class LcbBackup {
  const LcbBackup._();

  static const _appFolder = 'LaiCuiBa';
  static const _backupFolder = 'backups';

  /// Points every operation at a scratch directory. Tests write real files, and
  /// they must never land in the user's own backup folder.
  @visibleForTesting
  static Directory? overrideDirectory;

  /// Same directory `shared_preferences.json` lives in, so a user looking for
  /// their data finds both in one place.
  static Directory directory() {
    final override = overrideDirectory;
    if (override != null) return override;
    final sep = Platform.pathSeparator;
    final env = Platform.environment;
    final String base;
    if (Platform.isWindows) {
      base =
          '${env['APPDATA'] ?? Directory.current.path}$sep$_appFolder'
          '$sep$_appFolder';
    } else {
      // XDG-ish; the project only ships a Windows build, this keeps the service
      // testable anywhere without inventing a Windows path.
      final config =
          env['XDG_CONFIG_HOME'] ??
          '${env['HOME'] ?? Directory.current.path}$sep.config';
      base = '$config${sep}lai_cui_ba';
    }
    return Directory('$base$sep$_backupFolder');
  }

  /// Data keys the original lets the user pick one by one on 备份与恢复.
  static const categoryKeys = <String>{
    'sources',
    'danmaku',
    'trakt',
    'favorites',
    'history',
    'pages',
    'settings',
  };

  /// Keys that belong to 组件 rather than 外观与播放设置. They live inside the
  /// settings map but must survive when only the appearance settings are
  /// unticked.
  static const _componentKeys = <String>{
    'customPages',
    'homePageId',
    'widgetRepos',
    'widgetItems',
  };

  static int _bytes(Object? value) => utf8.encode(jsonEncode(value)).length;

  static List<Map<String, dynamic>> _maps(Object? raw) => [
    if (raw is List)
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
  ];

  static Map<String, dynamic> _asStringMap(Object? raw) => raw is Map
      ? Map<String, dynamic>.from(raw)
      : <String, dynamic>{};

  /// The real items shown when a category is expanded on 备份与恢复.
  static List<BackupItem> items(AppStore store, String category) {
    switch (category) {
      case 'sources':
        return [
          for (final source in store.sources)
            BackupItem(
              key: 'sources:${source.id}',
              category: category,
              title: source.name.trim().isEmpty ? '未命名源' : source.name,
              bytes: _bytes(source.toJson()),
            ),
        ];
      case 'favorites':
        return [
          for (final entry in store.favorites)
            BackupItem(
              key: 'favorites:${entry.key}',
              category: category,
              title: entry.title,
              bytes: _bytes(entry.toJson()),
            ),
        ];
      case 'history':
        return [
          for (final entry in store.history)
            BackupItem(
              key: 'history:${entry.key}',
              category: category,
              title: entry.title,
              detail: entry.episode,
              bytes: _bytes(entry.toJson()),
            ),
        ];
      case 'trakt':
        return [
          for (final entry in store.follows)
            BackupItem(
              key: 'trakt:${entry.key}',
              category: category,
              title: entry.title,
              bytes: _bytes(entry.toJson()),
            ),
          // 短剧追更同属追更数据，和云预约一起显示、可逐项取消。
          for (final entry in store.shortDramaFollows)
            BackupItem(
              key: 'trakt:${entry.key}',
              category: category,
              title: entry.title,
              detail: '短剧',
              bytes: _bytes(entry.toJson()),
            ),
        ];
      case 'danmaku':
        return [
          for (final raw in store.settings.danmakuSources)
            BackupItem(
              key: 'danmaku:${raw['id'] ?? ''}',
              category: category,
              title: '${raw['name'] ?? ''}',
              bytes: _bytes(raw),
            ),
        ];
      case 'pages':
        return [
          for (final raw in store.settings.widgetRepos)
            BackupItem(
              key: 'pages:${raw['id'] ?? ''}',
              category: category,
              title: '${raw['name'] ?? ''}'.trim().isEmpty
                  ? '未命名组件仓库'
                  : '${raw['name']}'.trim(),
              detail: '组件',
              bytes: _bytes(raw),
            ),
          for (final raw in store.settings.customPages)
            BackupItem(
              key: 'pages:${raw['id'] ?? ''}',
              category: category,
              title: '${raw['name'] ?? ''}'.trim().isEmpty
                  ? '未命名页面'
                  : '${raw['name']}'.trim(),
              detail: '组件',
              bytes: _bytes(raw),
            ),
        ];
      case 'settings':
        final appearance = <String, dynamic>{
          for (final entry in _asStringMap(store.exportBundle()['settings']).entries)
            if (!_componentKeys.contains(entry.key) &&
                entry.key != 'danmakuSources')
              entry.key: entry.value,
        };
        return [
          BackupItem(
            key: 'settings:settings',
            category: category,
            title: '外观与播放设置',
            bytes: _bytes(appearance),
          ),
        ];
      default:
        return const [];
    }
  }

  /// Real byte size of one exported category, computed from the same payload
  /// [write] puts on disk -- no invented numbers in the backup page.
  static int categoryBytes(AppStore store, String category) => items(
    store,
    category,
  ).fold<int>(0, (sum, item) => sum + item.bytes);

  static List<Map<String, dynamic>> _keep(
    Object? raw,
    String category,
    String Function(Map<String, dynamic>) idOf,
    Set<String> excluded,
  ) => [
    for (final item in _maps(raw))
      if (!excluded.contains('$category:${idOf(item)}')) item,
  ];

  /// Builds exactly the JSON [write] puts on disk. [categories] is the set of
  /// switched-on category rows; [excluded] holds the unticked item keys.
  static Map<String, dynamic> buildBundle(
    AppStore store, {
    Set<String>? categories,
    Set<String>? excluded,
    DateTime? exportedAt,
  }) {
    final selected = categories ?? Set<String>.from(categoryKeys);
    final drop = excluded ?? const <String>{};
    final base = store.exportBundle();
    final bundle = <String, dynamic>{
      'app': LcbAppInfo.name,
      'version': LcbAppInfo.version,
      'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    };

    if (selected.contains('sources')) {
      final sources = _keep(
        base['sources'],
        'sources',
        (item) => '${item['id'] ?? ''}',
        drop,
      );
      bundle['sources'] = sources;
      final ids = {for (final source in sources) source['id']};
      final current = base['current'];
      bundle['current'] =
          current is String && ids.contains(current)
              ? current
              : (sources.isEmpty ? null : sources.first['id']);
    }

    if (selected.contains('favorites')) {
      bundle['favorites'] = _keep(
        base['favorites'],
        'favorites',
        (item) => '${item['key'] ?? ''}',
        drop,
      );
      bundle['favoriteFolders'] = base['favoriteFolders'];
    }

    if (selected.contains('history')) {
      bundle['history'] = _keep(
        base['history'],
        'history',
        (item) => '${item['key'] ?? ''}',
        drop,
      );
    }

    if (selected.contains('trakt')) {
      bundle['follows'] = _keep(
        base['follows'],
        'trakt',
        (item) => '${item['key'] ?? ''}',
        drop,
      );
      bundle['shortDramaFollows'] = _keep(
        base['shortDramaFollows'],
        'trakt',
        (item) => '${item['key'] ?? ''}',
        drop,
      );
    }

    final settings = _asStringMap(base['settings']);
    if (!selected.contains('settings') ||
        drop.contains('settings:settings')) {
      settings.removeWhere(
        (key, _) => !_componentKeys.contains(key) && key != 'danmakuSources',
      );
    }
    if (!selected.contains('pages')) {
      for (final key in _componentKeys) {
        settings.remove(key);
      }
    } else {
      String idOf(Map<String, dynamic> item) => '${item['id'] ?? ''}';
      settings['widgetRepos'] = _keep(
        settings['widgetRepos'],
        'pages',
        idOf,
        drop,
      );
      settings['customPages'] = _keep(
        settings['customPages'],
        'pages',
        idOf,
        drop,
      );
    }
    if (!selected.contains('danmaku')) {
      settings.remove('danmakuSources');
    } else {
      settings['danmakuSources'] = _keep(
        settings['danmakuSources'],
        'danmaku',
        (item) => '${item['id'] ?? ''}',
        drop,
      );
    }
    if (settings.isNotEmpty) bundle['settings'] = settings;
    return bundle;
  }

  /// Suggested name for the native save dialog; [write] uses the same stem
  /// when the user accepts the default backup folder.
  static String suggestedFileName() => 'lcb-${_stamp(DateTime.now())}.json';

  /// Writes a bundle and returns the file it created.
  ///
  /// [categories] mirrors the original's per-category switches and [excluded]
  /// its per-item checkboxes: unticked data is left out of the file, so a
  /// "large local pack" can be dropped before export. [path] lets the user
  /// pick the destination in the native save dialog; without it the file
  /// lands in the app's own backup folder.
  static Future<BackupFile> write(
    AppStore store, {
    Set<String>? categories,
    Set<String>? excluded,
    String? path,
  }) async {
    final now = DateTime.now();
    final File file;
    if (path != null) {
      file = File(path);
      final parent = file.parent;
      if (!parent.existsSync()) parent.createSync(recursive: true);
    } else {
      final dir = directory();
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final stem = '${dir.path}${Platform.pathSeparator}lcb-${_stamp(now)}';
      // Two exports inside the same second must not overwrite each other.
      var candidate = File('$stem.json');
      var attempt = 2;
      while (candidate.existsSync()) {
        candidate = File('$stem-$attempt.json');
        attempt++;
      }
      file = candidate;
    }
    final bundle = buildBundle(
      store,
      categories: categories,
      excluded: excluded,
      exportedAt: now,
    );
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(bundle),
      flush: true,
    );
    return BackupFile(
      path: file.path,
      modified: file.lastModifiedSync(),
      bytes: file.lengthSync(),
    );
  }

  /// Newest first; empty when nothing was ever exported.
  static Future<List<BackupFile>> list() async {
    final dir = directory();
    if (!dir.existsSync()) return const [];
    final files = dir.listSync().whereType<File>().where(
      (file) => file.path.toLowerCase().endsWith('.json'),
    );
    final out = [
      for (final file in files)
        BackupFile(
          path: file.path,
          modified: file.lastModifiedSync(),
          bytes: file.lengthSync(),
        ),
    ];
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  static Future<void> delete(BackupFile backup) async {
    final file = File(backup.path);
    if (file.existsSync()) await file.delete();
  }

  /// Throws [FormatException] when the file is gone or is not a bundle; the
  /// caller shows the message and keeps the current data untouched.
  static Future<void> restore(AppStore store, String path) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FormatException('备份文件已不存在');
    }
    final Object? raw = jsonDecode(await file.readAsString());
    if (raw is! Map) {
      throw const FormatException('这不是一个有效的备份文件');
    }
    await store.importBundle(Map<String, dynamic>.from(raw));
  }

  static String _stamp(DateTime t) =>
      '${t.year}${_two(t.month)}${_two(t.day)}-'
      '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';

  static String _two(int value) => value.toString().padLeft(2, '0');
}
