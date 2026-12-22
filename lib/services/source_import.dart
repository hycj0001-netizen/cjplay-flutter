import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../models/models.dart';
import 'cat_bundle.dart' show parseCatSites;
import 'jar_address.dart';
import 'live_split.dart';
import 'local_script_store.dart' show appDataDirectory, stageLocalScript;

// 其余服务历史上都从本文件取 appDataDirectory；转发到唯一定义处，避免改动
// 十几个 import 点，也保证不会再出现第二套目录定义。
export 'local_script_store.dart' show appDataDirectory;
import 'site_parser.dart';
import 'source_package.dart';
import 'uz_video_split.dart';

/// What one local import run produced.
///
/// Every entry is created from a file that was actually read: a config with
/// sites, a live list with channels, or a spider file kept for the runtime that
/// will execute it later. Nothing here talks to the network, which is why these
/// are the "添加资源" entries this build can make genuinely real.
class ImportOutcome {
  final List<SourceInfo> sources = [];

  /// Human-readable reason per file that produced nothing ("notes.mkv：不支持").
  final List<String> skipped = [];

  int get count => sources.length;
  bool get isEmpty => sources.isEmpty;

  /// One line the UI can drop in a toast.
  String get summary {
    if (sources.isEmpty) {
      return skipped.isEmpty ? '没有可导入的文件' : skipped.first;
    }
    final head = '导入了 ${sources.length} 个资源';
    if (skipped.isEmpty) return head;
    return '$head，跳过 ${skipped.length} 个：${skipped.first}';
  }
}

const _jsonExt = {'json'};
const _liveExt = {'m3u', 'm3u8'};
const _textExt = {'txt'};
/// Spiders this build can actually run on at least one platform.
const _spiderExt = {'py', 'js'};

/// Recognised, but with no runtime on either platform: a php file can never
/// become a working source, so no import path may create a card from one.
/// Kept separate from [_spiderExt] so the batch paths (folder / ZIP) can drop
/// these *and say how many they dropped* instead of skipping them in silence.
const _unrunnableExt = {'php'};
/// Both our `.lcb` name and the BieCuiLe `.bcl` name for the same envelope.
const _packageExt = SourcePackage.extensions;

/// Extensions the file picker offers for 导入文件.
///
/// PHP is deliberately absent, and [_unrunnableExt] enforces the same rule on
/// the folder / ZIP paths, so php is unrunnable through every entry point
/// rather than only through the picker.
const importableExtensions = [
  'json',
  'txt',
  'm3u',
  'm3u8',
  'py',
  'js',
  'lcb',
  'bcl',
];

/// Imports each path independently and collects what worked.
///
/// [scriptDir] only injects the copy destination in tests; production uses
/// `localScriptDirectory()` inside [stageLocalScript].
Future<ImportOutcome> importPaths(
  Iterable<String> paths, {
  Directory? scriptDir,

  /// Internal seam: importDirectory stages cat bundles first, then hands the
  /// same outcome to the ordinary file importer so ids stay unique.
  ImportOutcome? targetOutcome,
}) async {
  final outcome = targetOutcome ?? ImportOutcome();
  for (final path in paths) {
    await _importOne(path, outcome, scriptDir: scriptDir);
  }
  return outcome;
}

/// Recursively imports every source-shaped file under [dir].
///
/// This is the original's 导入文件夹里的源: a folder that holds a TVBox config
/// plus its `py` spiders becomes one config source and one source per spider.
Future<ImportOutcome> importDirectory(
  String dir, {
  int limit = 400,
  Directory? scriptDir,
}) async {
  final directory = Directory(dir);
  if (!directory.existsSync()) {
    final outcome = ImportOutcome()..skipped.add('文件夹不存在：$dir');
    return outcome;
  }

  final entries = directory.listSync(recursive: true, followLinks: false);

  // A catvod bundle is a directory of `index.js` + `index.config.js`, not a
  // pair of TVBox spider files. One bundle = one cat source, even when a ZIP
  // carries several of them side by side.
  //
  // Recognition goes through `_catBundleDirOf`, the same test the single-file
  // and ZIP paths use, so one `index.js` does not import as a cat source from
  // one entry point and as a plain js spider from another.
  final catDirs = <String>{};
  for (final entity in entries) {
    if (entity is! File) continue;
    final catDir = _catBundleDirOf(entity.path);
    if (catDir != null) catDirs.add(catDir);
  }

  final files = <String>[];
  var unrunnable = 0;
  for (final entity in entries) {
    if (entity is! File) continue;
    if (_isCatBundleEntry(entity.path, catDirs)) continue;
    if (_unrunnableExt.contains(_extOf(entity.path))) {
      unrunnable++;
      continue;
    }
    if (!_known(entity.path)) continue;
    files.add(entity.path);
    if (files.length >= limit) break;
  }
  files.sort();

  final outcome = ImportOutcome();
  final sortedCatDirs = catDirs.toList()..sort();
  for (final dir in sortedCatDirs) {
    _addCatSource(outcome, dir);
  }
  await importPaths(files, scriptDir: scriptDir, targetOutcome: outcome);
  if (unrunnable > 0) {
    outcome.skipped.add('$unrunnable 个 php 文件：本版没有 PHP 运行时，未导入');
  }
  return outcome;
}

/// Unpacks [zipPath] into the app's own folder, then imports the result.
///
/// Entries with `..` or an absolute path are dropped so a hostile archive cannot
/// write outside the target directory.
Future<ImportOutcome> importZip(
  String zipPath, {
  Directory? unpackTo,
  Directory? scriptDir,
}) async {
  final file = File(zipPath);
  if (!file.existsSync()) {
    final outcome = ImportOutcome()..skipped.add('ZIP 不存在：$zipPath');
    return outcome;
  }

  final stem = _stem(_baseName(zipPath));
  final target =
      unpackTo ??
      Directory(
        '${appDataDirectory().path}${Platform.pathSeparator}imported'
        '${Platform.pathSeparator}${sanitizeImportSegment(stem)}',
      );

  // Validate before touching the disk: a truncated download or an HTML error
  // page saved as `.zip` used to reach `deleteSync` first, taking the package
  // already imported under the same name down with it.
  //
  // Read the archive through a file stream, never `readAsBytes`: market
  // packages carry jars and cover images and run to hundreds of megabytes, and
  // the whole file in RAM on top of the file being written is what took the
  // app down on a large pack. Entries are read one at a time instead. The
  // stream holds the file open, so it is closed on every path out of here --
  // Windows keeps a locked ZIP unreplaceable until the handle goes away.
  final input = InputFileStream(zipPath);
  final Archive archive;
  try {
    archive = ZipDecoder().decodeStream(input);
  } on Object {
    input.close();
    final outcome = ImportOutcome()
      ..skipped.add('不是有效的 ZIP：${_baseName(zipPath)}');
    return outcome;
  }

  try {
    final bool wrote;
    try {
      wrote = _unpackArchive(archive, target);
    } on Object {
      final outcome = ImportOutcome()
        ..skipped.add('解压失败：${_baseName(zipPath)}');
      return outcome;
    }
    if (!wrote) {
      // The previous package is still in place; importing it again would only
      // duplicate its sources.
      final outcome = ImportOutcome()
        ..skipped.add('ZIP 里没有可导入的文件：${_baseName(zipPath)}');
      return outcome;
    }
  } finally {
    input.close();
  }
  return importDirectory(target.path, scriptDir: scriptDir);
}

/// Imports the configs the user ticked in 「选择要导入的配置」.
///
/// Unlike [importZip] (which flattens everything into independent sources),
/// this keeps the archive's directory layout so a config can still find its
/// `./custom_spider_cat.jar` and `./lib/xxx.js` dependencies. Relative paths
/// inside the config are rewritten to absolute paths at import time -- the
/// same "import once, freeze the address" rule local py sources use -- so the
/// runtime needs no changes and every downstream consumer sees a real path.
///
/// [packageName] becomes the group name so the resource page shows one chip
/// per imported zip (原版「小虎斑 1」). [unpackTo] injects the extraction
/// directory in tests; production uses `imported/<package>` under app data.
Future<ImportOutcome> importZipConfigs(
  String zipPath,
  Iterable<String> selectedPaths, {
  required String packageName,
  Directory? unpackTo,
}) async {
  final outcome = ImportOutcome();
  final file = File(zipPath);
  if (!file.existsSync()) {
    outcome.skipped.add('压缩包不存在：$zipPath');
    return outcome;
  }
  final target =
      unpackTo ??
      Directory(
        '${appDataDirectory().path}${Platform.pathSeparator}imported'
        '${Platform.pathSeparator}${sanitizeImportSegment(packageName)}',
      );
  // Validate before touching the disk: a truncated download or an HTML error
  // page saved as `.zip` used to reach `deleteSync` first, taking the package
  // already imported under the same name down with it.
  //
  // Streamed, not `readAsBytes`: a market pack's jars and covers make the
  // archive far larger than the extracted configs, and holding all of it in
  // RAM exhausted memory on big packs. The stream locks the file on Windows,
  // so every exit from here goes through the `finally` that closes it.
  final input = InputFileStream(zipPath);
  try {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } on Object {
      outcome.skipped.add('不是有效的 ZIP：${_baseName(zipPath)}');
      return outcome;
    }
    // Entry names only -- listing them reads no content, and the membership
    // test below has to keep working after the stream is closed.
    final archiveFiles = <String>{
      for (final entry in archive)
        if (entry.isFile) entry.name.replaceAll('\\', '/'),
    };

    // Unpack into a staging area beside `imported/` and swap it in only after
    // every file landed. The previous package is either left exactly as it was
    // or replaced as a whole — never deleted up front and then half-written.
    // A rename moves no data, so the extra step costs one directory operation,
    // not a second copy of the package.
    final bool wrote;
    try {
      wrote = _unpackArchive(archive, target);
    } on Object {
      outcome.skipped.add('解压失败：${_baseName(zipPath)}');
      return outcome;
    }
    if (!wrote) {
      outcome.skipped.add('ZIP 里没有文件：${_baseName(zipPath)}');
      return outcome;
    }
    input.close();

    // Deduplicated: an archive can offer the same entry twice, and importing
    // it twice would leave two sources pointing at one file.
    final selectedList = selectedPaths
        .map((s) => s.replaceAll('\\', '/'))
        .toSet()
        .toList();
    for (final path in selectedList) {
      // Only extract entries that were actually in the archive, so a forged
      // selection path cannot point the source at an arbitrary local file.
      if (!archiveFiles.contains(path)) continue;
      final configFile = File(
        '${target.path}${Platform.pathSeparator}'
        '${path.replaceAll('/', Platform.pathSeparator)}',
      );
      if (!configFile.existsSync()) continue;

      // A catvod bundle counts as one source, not one js spider. Its path is
      // listed in the picker as `.../index.js`; stage the whole extracted
      // directory and let the cat host read it from there.
      //
      // The sibling `index.config.js` is required, matching how the folder
      // import and the picker recognise a bundle: a lone `index.js` that merely
      // parses is an ordinary js spider, and typing it as a cat source would
      // hand the cat host a directory with no configuration in it.
      final lower = path.toLowerCase();
      final isBundleEntry =
          lower.endsWith('/index.js') || lower == 'index.js';
      final hasConfig =
          isBundleEntry &&
          File(
            p.join(configFile.parent.path, 'index.config.js'),
          ).existsSync();
      if (hasConfig) {
        final text = await _readText(configFile);
        if (parseCatSites(text).isNotEmpty) {
          _addCatSource(
            outcome,
            configFile.parent.path,
            name: _catSourceDisplayName(path, fallback: packageName),
            groupName: packageName,
          );
          continue;
        }
      }

      final parsed = parseConfig(await _readText(configFile));
      if (!parsed.ok || parsed.sites.isEmpty) continue;

      final configDir = configFile.parent.path;
      final parentId = _newId(outcome);
      final name = _configDisplayName(path);
      outcome.sources.add(
        SourceInfo(
          id: parentId,
          type: parsed.isPureCms ? 'cms' : 'tvbox',
          name: name,
          url: configFile.path,
          spider: _jarAddress(_absolutize(parsed.spider, configDir)),
          sites: [
            for (final site in parsed.sites)
              site.copyWith(
                api: _absolutize(site.api, configDir),
                ext: _absolutize(site.ext, configDir),
              ),
          ],
          homeSite: parsed.sites.first.key,
          groupName: packageName.trim(),
        ),
      );
      outcome.sources.addAll(
        liveSourcesFrom(
          parsed.lives,
          parentId: parentId,
          parentName: packageName.trim(),
        ),
      );
    }
    return outcome;
  } finally {
    input.close();
  }
}

/// Resolves a config-relative address (`./lib/x.js`) against the directory the
/// config was extracted into. Absolute http/file addresses pass through.
String _absolutize(String value, String configDir) {
  final address = value.trim();
  if (address.isEmpty) return '';
  if (!address.startsWith('./') && !address.startsWith('../')) return value;
  return p.normalize(p.join(configDir, address.replaceAll('/', p.separator)));
}

/// A jar address is frozen into the `file://` form FongMi/TVBox's JarLoader
/// understands, rather than a bare absolute path. Remote (`http(s)`) and
/// `url;md5;checksum` addresses are left untouched; only a local absolute path
/// produced by [_absolutize] gets the scheme. `site.api`/`site.ext` stay bare:
/// the js/py runtime reads them with `File(path)` directly.
String _jarAddress(String value) {
  final raw = value.trim();
  if (raw.isEmpty) return raw;
  if (raw.toLowerCase().startsWith('file:')) return raw;
  final parsed = JarAddress.tryParse(raw);
  // Malformed declarations are left verbatim so the runtime reports them.
  if (parsed == null) return raw;
  if (parsed.isRemote || parsed.hasDeclaredDigest) return raw;
  // Keep the path literal: FongMi/TVBox's Path.local only strips "file:/" and
  // never URL-decodes, so percent-encoding a Chinese dir (Uri.file) makes the
  // jar unfindable. `file://` + an absolute path is the native TVBox form.
  return 'file://${parsed.location}';
}

String _configDisplayName(String archivePath) {
  final parts = archivePath.split('/');
  final file = parts.isEmpty ? archivePath : parts.last;
  final dot = file.lastIndexOf('.');
  return dot <= 0 ? file : file.substring(0, dot);
}

/// Two cat bundles in one ZIP both end in `index.js`; the folder is the name
/// the user can tell apart (`甲/index.js` → `甲`).
String _catSourceDisplayName(
  String archivePath, {
  required String fallback,
}) {
  final parts = archivePath.split('/');
  if (parts.length >= 2 && parts[parts.length - 2].isNotEmpty) {
    return parts[parts.length - 2];
  }
  return fallback.trim().isEmpty ? _configDisplayName(archivePath) : fallback.trim();
}

/// Counts channels in an M3U / TXT live list.
///
/// `#EXTINF` wins when present (each one is a channel); otherwise bare URLs are
/// counted, which is the shape a plain TXT list uses.
int countLiveChannels(String text) {
  var tagged = 0;
  var urls = 0;
  for (final line in const LineSplitter().convert(text)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.startsWith('#')) {
      if (trimmed.toUpperCase().startsWith('#EXTINF')) tagged++;
      continue;
    }
    if (trimmed.contains('://')) urls++;
  }
  return tagged > 0 ? tagged : urls;
}

Future<void> _importOne(
  String path,
  ImportOutcome outcome, {
  Directory? scriptDir,
}) async {
  final base = _baseName(path);
  final file = File(path);
  if (!file.existsSync()) {
    outcome.skipped.add('$base：文件不存在');
    return;
  }
  // The file picker can hand us a catvod `index.js` directly; treat its whole
  // directory as one cat source instead of one dead js spider card. The folder
  // and ZIP paths stage their own bundles before they get here.
  final catDir = _catBundleDirOf(path);
  if (catDir != null) {
    _addCatSource(outcome, catDir);
    return;
  }
  final ext = _extOf(path);
  if (_unrunnableExt.contains(ext)) {
    outcome.skipped.add('$base：本版没有 PHP 运行时，未导入');
    return;
  }
  if (!_known(path)) {
    outcome.skipped.add('$base：不支持的文件类型');
    return;
  }

  // .lcb / .bcl is a resource package: several sources in one JSON envelope.
  // Read it with the same decoder we export with, so a package from BieCuiLe
  // imports here and one from here imports there.
  //
  // A package may carry php sources: the original has a PHP runtime, so its
  // exports legitimately hold them, and a restore has to stay whole rather than
  // drop part of the user's own config. Only loose php *files* are refused
  // (see [_unrunnableExt]) -- that is where a dead card would otherwise appear
  // out of a folder or an archive without anyone asking for it.
  if (_packageExt.contains(ext)) {
    try {
      final sources = SourcePackage.decode(await _readText(file));
      outcome.sources.addAll(sources);
    } on Object catch (error) {
      outcome.skipped.add('$base：$error');
    }
    return;
  }

  // A TVBox config can be a .json, or a .txt that is one site per line.
  if (_jsonExt.contains(ext) || _textExt.contains(ext)) {
    final raw = await _readText(file);
    final split = UzVideoSplit.fromText(
      raw,
      idSeed: uzVideoIdSeed(path),
      idFor: (_) => _newId(outcome),
    );
    if (split != null) {
      outcome.sources.addAll(split.sources);
      outcome.skipped.add('$base：拆出 ${split.sources.length} 个可用源，跳过 ${split.skipped} 个不兼容插件');
      return;
    }
    final parsed = parseConfig(raw);
    if (parsed.ok && parsed.count > 0) {
      final parentId = _newId(outcome);
      final parentName = _stem(base);
      outcome.sources.add(
        SourceInfo(
          id: parentId,
          type: parsed.isPureCms ? 'cms' : 'tvbox',
          name: parentName,
          url: path,
          sites: parsed.sites,
          homeSite: parsed.sites.first.key,
          spider: parsed.spider,
        ),
      );
      outcome.sources.addAll(
        liveSourcesFrom(parsed.lives, parentId: parentId, parentName: parentName),
      );
      return;
    }
    if (_textExt.contains(ext)) {
      final channels = countLiveChannels(raw);
      if (channels > 0) {
        outcome.sources.add(
          SourceInfo(
            id: _newId(outcome),
            type: 'live',
            name: _stem(base),
            url: path,
            channelCount: channels,
          ),
        );
        return;
      }
    }
    outcome.skipped.add('$base：${parsed.error ?? '没有可用的站点'}');
    return;
  }

  if (_liveExt.contains(ext)) {
    final channels = countLiveChannels(await _readText(file));
    if (channels == 0) {
      outcome.skipped.add('$base：没读到频道');
      return;
    }
    outcome.sources.add(
      SourceInfo(
        id: _newId(outcome),
        type: 'live',
        name: _stem(base),
        url: path,
        channelCount: channels,
      ),
    );
    return;
  }

  // py / js: the file is copied into the app's data directory so deleting the
  // original (e.g. on the Desktop) cannot break the source. The copy becomes a
  // single site, which is exactly what `scriptSitesOf()` would otherwise
  // synthesise at runtime -- writing it back makes the card ("1 个站点"), 检测
  // and search agree instead of showing "待联网拉取" on one hand and a working
  // home feed on the other. php never reaches this branch: it is filtered by
  // [_unrunnableExt] before [_known] is consulted.
  if (ext == 'py' || ext == 'js') {
    final staged = await stageLocalScript(path, directory: scriptDir);
    final id = _newId(outcome);
    final name = _stem(base);
    outcome.sources.add(
      SourceInfo(
        id: id,
        type: ext,
        name: name,
        url: staged.path,
        sites: [SiteInfo(key: id, name: name, api: staged.path)],
      ),
    );
    return;
  }
  outcome.sources.add(
    SourceInfo(id: _newId(outcome), type: ext, name: _stem(base), url: path),
  );
}

bool _known(String path) {
  final ext = _extOf(path);
  return _jsonExt.contains(ext) ||
      _liveExt.contains(ext) ||
      _textExt.contains(ext) ||
      _spiderExt.contains(ext) ||
      _packageExt.contains(ext);
}

String _extOf(String path) {
  final name = _baseName(path);
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '';
  return name.substring(dot + 1).toLowerCase();
}

/// Directory of a catvod bundle when [path] is its `index.js` /
/// `index.config.js`. A bare `index.js` is not enough: ordinary script files can
/// carry that name too. Real bundles pair it with `index.config.js` and declare
/// catvod sites via `meta:{key:...}`.
String? _catBundleDirOf(String path) {
  final name = _baseName(path).toLowerCase();
  if (name != 'index.js' && name != 'index.config.js') return null;
  final dir = File(path).parent;
  final index = File(p.join(dir.path, 'index.js'));
  final config = File(p.join(dir.path, 'index.config.js'));
  if (!index.existsSync() || !config.existsSync()) return null;
  return _catBundleDirFromIndex(index);
}

String? _catBundleDirFromIndex(File indexJs) {
  try {
    return parseCatSites(indexJs.readAsStringSync()).isEmpty
        ? null
        : indexJs.parent.path;
  } on Object {
    // Unreadable/binary index.js is never a catvod bundle we can recognise.
    return null;
  }
}

/// True for every file inside a bundle directory, not just its two canonical
/// names. A multi-file bundle `require`s its own helpers, and importing those
/// as standalone js spiders produces cards that fail the moment they open.
bool _isCatBundleEntry(String path, Set<String> catDirs) =>
    catDirs.any((dir) => p.isWithin(dir, path));

/// Turns one staged bundle directory into a runnable cat source.
///
/// The URL is a `file://` pointer at `index.js`; CatBundle strips the last
/// segment and loads the directory directly, so no md5 fetch is involved.
void _addCatSource(
  ImportOutcome outcome,
  String dir, {
  String? name,
  String? groupName,
}) {
  final index = File(p.join(dir, 'index.js'));
  final fallback = _stem(_baseName(dir));
  try {
    final sites = parseCatSites(index.readAsStringSync());
    if (sites.isEmpty) return;
    final label = (name ?? '').trim().isEmpty ? fallback : name!.trim();
    outcome.sources.add(
      SourceInfo(
        id: _newId(outcome),
        type: 'cat',
        name: label,
        url: Uri.file(index.path).toString(),
        sites: sites,
        homeSite: sites.first.key,
        groupName: groupName?.trim().isEmpty == false ? groupName!.trim() : '',
      ),
    );
  } on Object catch (error) {
    outcome.skipped.add('$fallback：读取猫源包失败：$error');
  }
}

String _baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]'));
  return parts.isEmpty ? path : parts.last;
}

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}

/// Folds any label into exactly one directory name under `imported/`.
///
/// Both ZIP entry points derive their target folder from this label and move
/// the previous directory aside when the new one lands, so a label of plain
/// dots is not cosmetic: `..` resolves to the app data root and `...` one level
/// above `imported/`, and that move would take the user's sources, settings and
/// cache with it. Windows also strips trailing dots and spaces and refuses the
/// reserved device names, so those are folded here instead of failing at
/// `createSync`.
String sanitizeImportSegment(String value) {
  var cleaned = value
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .replaceAll(RegExp(r'[\x00-\x1f]'), '')
      .trim();
  cleaned = cleaned.replaceAll(RegExp(r'[.\s]+$'), '');
  if (cleaned.isEmpty) return 'package';
  if (RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])$', caseSensitive: false)
      .hasMatch(cleaned)) {
    return '_$cleaned';
  }
  return cleaned;
}

/// Microsecond stamps collide when a folder holds hundreds of files, so the
/// per-run index is folded in.
String _newId(ImportOutcome outcome) =>
    '${DateTime.now().microsecondsSinceEpoch}-${outcome.sources.length}';

Future<String> _readText(File file) async {
  final bytes = await file.readAsBytes();
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // Plenty of local M3U lists in this market are GBK; latin1 keeps the
    // structure readable ("名称 + 一行一个地址") even when the names come out
    // garbled, which is enough to count channels and to keep the file.
    return latin1.decode(bytes);
  }
}

/// A ZIP entry worth writing: a regular file whose normalised name stays
/// inside the extraction directory.
bool _importable(ArchiveFile entry) {
  if (!entry.isFile) return false;
  final name = entry.name.replaceAll('\\', '/');
  return !name.startsWith('/') && !name.contains('..');
}

/// Writes [archive] underneath [target] through a staging directory.
///
/// Returns false when the archive held no file worth writing. Throws when the
/// writing itself failed — a staging directory is cleaned up either way, and
/// whatever [target] already held is left untouched.
bool _unpackArchive(Archive archive, Directory target) {
  final staging = _stagingFor(target);
  final retired = Directory('${staging.path}__old');
  _deleteTreeQuietly(staging);
  staging.createSync(recursive: true);

  var written = 0;
  try {
    for (final entry in archive) {
      if (!_importable(entry)) continue;
      final name = entry.name.replaceAll('\\', '/');
      final out = File('${staging.path}${Platform.pathSeparator}'
          '${name.replaceAll('/', Platform.pathSeparator)}');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(Uint8List.fromList(entry.content));
      written++;
    }
    if (written == 0) {
      _deleteTreeQuietly(staging);
      return false;
    }
    // Move the old directory aside, put the new one in its place, and move the
    // old one back if that last rename cannot happen.
    target.parent.createSync(recursive: true);
    if (target.existsSync()) target.renameSync(retired.path);
    try {
      staging.renameSync(target.path);
    } on Object {
      if (retired.existsSync()) retired.renameSync(target.path);
      rethrow;
    }
  } on Object {
    _deleteTreeQuietly(staging);
    rethrow;
  }
  _deleteTreeQuietly(retired);
  return true;
}

/// Staging directory for [target]: `<parent>__staging__<name>`, a sibling of
/// `imported/` rather than a child, so a half-written extraction never looks
/// like an imported package to anything that lists them.
Directory _stagingFor(Directory target) => Directory(
  '${target.parent.path}__staging__${p.basename(target.path)}',
);

void _deleteTreeQuietly(Directory dir) {
  try {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  } on Object {
    // A leftover costs disk space only; the caller already reported failure.
  }
}
