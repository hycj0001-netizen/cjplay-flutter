// The constructor takes clean public names (`adb`, `cacheDir`) that feed
// underscore fields, which cannot be `this.`-bound without exposing the
// underscore in the API.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

import 'jar_address.dart';
import 'source_import.dart' show appDataDirectory;

/// Runs one `adb` command and returns its stdout.
///
/// Args never contain `-s <serial>`; the runner adds it. A non-zero exit must
/// throw — callers that expect a miss (a `stat` on a file that is not there)
/// fold that into the shell command itself with `|| echo MISSING`.
typedef AdbRunner = Future<String> Function(List<String> args);

/// A jar delivery failure worth showing the user as-is.
class JarStagerException implements Exception {
  const JarStagerException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Copies a spider jar from this machine into the guest's app data so the
/// compat host's `DexClassLoader` can open it.
///
/// The host does **not** fetch jars. Handed `http://10.0.2.2:18099/spider.jar`
/// it splits the address on `/` and hands the pieces to `DexPathList`, then
/// reports `spider class not found`. So a remote jar is downloaded here first
/// and only ever reaches the guest as a local file.
///
/// Three details are load-bearing and were found by trial on a live host:
///
/// * **The file must be owned by the app, mode 400.** Root-owned files are
///   unreadable to the host; world-writable ones are refused by ART
///   ("Writable dex file is not allowed"). `chown` then `chmod 400` is the
///   only combination that loads.
/// * **Any path works.** The host accepts whatever readable path it is given,
///   so we use our own `lcb-jars/<md5>.jar` instead of copying its
///   `desktop_spider/<md5>/tvbox/` layout.
/// * **Pushing needs root adbd.** The package is not debuggable, so `run-as`
///   is unavailable and the only way into `/data/user/0/<pkg>/files` is a root
///   shell.
///
/// A jar is addressed by `<path>|<size>|<mtime>` hashed to its file name, so
/// editing a jar in place produces a new name and a fresh push instead of
/// silently reusing the old dex.
class JarStager {
  JarStager({
    required AdbRunner adb,
    this.hostPackage = 'com.langhuan.tv',
    Directory? cacheDir,
    HttpClient Function()? clientFactory,
    DateTime Function()? clock,
    this.maxBytes = 128 << 20,
    this.downloadTimeout = const Duration(seconds: 30),
  })  : _adb = adb,
        _cacheDir = cacheDir,
        _clientFactory = clientFactory ?? HttpClient.new,
        _clock = clock ?? DateTime.now;

  /// The guest package whose data dir receives the jars. Shared-env phase
  /// points at the reference client's host; the own-guest phase only changes
  /// this one string.
  final String hostPackage;

  /// Refuse anything bigger. A spider jar is a few MB; 128 MB is the same
  /// ceiling [JarBridge] uses for its read-only copy.
  final int maxBytes;

  /// No single connect/headers/body wait may exceed this, so a stalled server
  /// cannot hold a source open forever. Applies to checksum documents too.
  final Duration downloadTimeout;

  final AdbRunner _adb;
  final Directory? _cacheDir;
  final HttpClient Function() _clientFactory;
  final DateTime Function() _clock;

  /// Where jars land inside the guest.
  String get guestDir => '$_filesDir/lcb-jars';

  String get _filesDir => '/data/user/0/$hostPackage/files';

  /// Guest paths already verified in this process, and pushes in flight. Both
  /// are keyed by guest path, which is content-derived, so neither can serve a
  /// stale jar.
  final Set<String> _staged = <String>{};
  final Map<String, Future<String>> _inflight = <String, Future<String>>{};

  /// Local resolutions in flight, keyed by the parsed address shape. Two sites
  /// of one source can start through [RemoteJarHost] at once; without this
  /// both would open the same `.part` file and fight over it.
  final Map<String, Future<File>> _resolvingLocal = <String, Future<File>>{};

  /// `.part` files currently being written, so stale-cache pruning never
  /// deletes a concurrent download's temporary file.
  final Set<String> _writingParts = <String>{};

  int? _uid;

  /// Resolves [address] to a path inside the guest, pushing the jar if the
  /// guest does not already hold that exact version.
  ///
  /// Accepts the three shapes a config can carry: a bare absolute path, the
  /// `file://<path>` form [jarAddress] freezes, and `http(s)` (optionally
  /// `url;md5;hash`).
  Future<String> stage(String address) async {
    final local = await _localJarFor(address);
    final guest = '$guestDir/${await _keyFor(local)}.jar';

    final running = _inflight[guest];
    if (running != null) return running;
    if (_staged.contains(guest)) return guest;

    final pending = _deliver(local, guest);
    _inflight[guest] = pending;
    try {
      return await pending;
    } finally {
      _inflight.remove(guest);
    }
  }

  // -- delivery ------------------------------------------------------------

  Future<String> _deliver(File local, String guest) async {
    final size = await local.length();
    final uid = await _appUid();

    await _sh('mkdir -p ${_q(guestDir)}');
    // The directory has to be traversable by the app too: root's default
    // 0700 on a fresh mkdir is already right, but a re-used directory is not
    // guaranteed to be.
    await _sh('chown $uid:$uid ${_q(guestDir)}; chmod 700 ${_q(guestDir)}');

    if (await _remoteSize(guest) != size) {
      await _run(['push', local.path, guest], '推送 jar');
      await _sh('chown $uid:$uid ${_q(guest)}; chmod 400 ${_q(guest)}');
    }

    // Read the result back rather than trusting the commands above: a failed
    // chown leaves a jar that exists, has the right size, and still cannot be
    // loaded, which would surface much later as "class not found".
    final probe = await _sh(
      "stat -c '%s %u' ${_q(guest)} 2>/dev/null || echo MISSING",
    );
    final fields = probe.trim().split(RegExp(r'\s+'));
    if (fields.length != 2 || fields[0] == 'MISSING') {
      throw JarStagerException('jar 没有落到兼容环境里：$guest');
    }
    final gotSize = int.tryParse(fields[0]);
    final gotUid = int.tryParse(fields[1]);
    if (gotSize != size) {
      throw JarStagerException(
        'jar 传输不完整（$gotSize/$size 字节）：$guest',
      );
    }
    if (gotUid != uid) {
      throw JarStagerException(
        'jar 的属主不是兼容环境的应用（$gotUid，应为 $uid），dex 无法加载：$guest',
      );
    }
    _staged.add(guest);
    await _pruneStale();
    return guest;
  }

  /// Drops jars left behind by earlier imports that this process does not use.
  ///
  /// A jar's guest name is `<path>|<size>|<mtime>` hashed, so re-importing a
  /// config pack (which unpacks to a new directory, and often re-dates the
  /// file) produces a new name and a fresh push every time -- while the old
  /// copy stays in the guest's `lcb-jars/`, 4.9MB each. Nothing ever read
  /// those, they just accumulated.
  ///
  /// Unlinking an older jar cannot pull a dex out from under a running spider:
  /// ART mmaps the file it loaded, and the mapping outlives the name. What
  /// this process staged stays for the rest of the session, so a site the user
  /// is currently browsing is never dropped between visits.
  ///
  /// Best effort by design: leftover bytes cost disk space, and a failure here
  /// must not fail a delivery that already succeeded.
  Future<void> _pruneStale() async {
    try {
      final listing = await _sh('ls ${_q(guestDir)} 2>/dev/null || true');
      // Build the keep set after the listing: a delivery that started while
      // `ls` was in flight may have pushed its jar without recording it in
      // [_staged] yet, so only [_inflight] knows that jar is still needed.
      final keep = <String>{
        for (final path in _staged) p.basename(path),
        for (final path in _inflight.keys) p.basename(path),
      };
      final stale = <String>[
        for (final line in listing.split('\n'))
          if (line.trim().endsWith('.jar') && !keep.contains(line.trim()))
            line.trim(),
      ];
      if (stale.isEmpty) return;
      await _sh('rm -f ${stale.map((n) => _q('$guestDir/$n')).join(' ')}');
    } on Object catch (e) {
      debugPrint('LcbJarStager prune: $e');
    }
  }

  /// Size of [guest], or -1 when it is not there.
  Future<int> _remoteSize(String guest) async {
    final out = await _sh("stat -c %s ${_q(guest)} 2>/dev/null || echo MISSING");
    final text = out.trim();
    if (text == 'MISSING') return -1;
    return int.tryParse(text) ?? -1;
  }

  /// uid of the guest app, read off a directory it already owns.
  ///
  /// `dumpsys package` would work too, but parsing it is brittle and the uid
  /// is already spelled out by the filesystem.
  Future<int> _appUid() async {
    final cached = _uid;
    if (cached != null) return cached;
    final out = await _sh("stat -c %u ${_q(_filesDir)} 2>/dev/null || echo 0");
    final uid = int.tryParse(out.trim()) ?? 0;
    if (uid <= 0) {
      throw JarStagerException(
        '读不到兼容环境的应用 uid（$hostPackage 是否已安装并启动过？）',
      );
    }
    return _uid = uid;
  }

  // -- resolving the source -------------------------------------------------

  /// Turns a config address into a local file that exists. Address shapes
  /// (remote URL, `url;md5;…`, local path / `file://`) are parsed by
  /// [JarAddress], shared with Android's `JarAddress` / `JarBridge`.
  ///
  /// Concurrent calls for one address share one in-flight resolution. The
  /// actual download writes a fixed `.part` beside the cache file, so two
  /// simultaneous downloads would truncate or delete each other's temp file.
  Future<File> _localJarFor(String address) {
    final JarAddress parsed;
    try {
      parsed = JarAddress.parse(address);
    } on FormatException catch (e) {
      throw JarStagerException(e.message);
    }
    final key = _localKey(parsed);
    final pending = _resolvingLocal[key];
    if (pending != null) return pending;

    late final Future<File> future;
    future = _resolveLocal(parsed).whenComplete(() {
      if (identical(_resolvingLocal[key], future)) {
        _resolvingLocal.remove(key);
      }
    });
    _resolvingLocal[key] = future;
    return future;
  }

  /// The identity of one local resolution: the parsed shape, not the raw
  /// string, so surrounding whitespace that produces the same plan shares a
  /// download.
  static String _localKey(JarAddress parsed) {
    if (!parsed.isRemote) return 'local|${parsed.localPath}';
    final digest = parsed.md5 ?? parsed.md5Url ?? '';
    return 'remote|${parsed.location}|$digest';
  }

  Future<File> _resolveLocal(JarAddress parsed) async {
    if (parsed.isRemote) return _download(parsed);
    final path = parsed.localPath;
    final file = File(path);
    if (!await file.exists()) {
      throw JarStagerException('jar 不在本机：$path');
    }
    return file;
  }

  /// Downloads a remote jar into the local cache and returns the file.
  ///
  /// Freshness follows the shared contract:
  ///
  /// * A declared md5 pins one immutable version. The cache file name carries
  ///   the digest, a hit is verified against the file's bytes, and the entry
  ///   never expires by age; a tampered cache file is fetched again.
  /// * Without a declared digest there is nothing to verify, so the cache
  ///   falls back to a 24-hour TTL: re-fetching a multi-megabyte jar on every
  ///   source load would make switching sites feel broken, while keeping it
  ///   forever would pin a spider the author has since updated.
  Future<File> _download(JarAddress jar) async {
    final url = jar.location;
    // A declared digest may point at a checksum document instead of spelling
    // the hash out in the config. Resolve it before naming the cache file so
    // both declaration forms share one content-addressed name.
    var wantMd5 = jar.md5;
    final md5Url = jar.md5Url;
    if (wantMd5 == null && md5Url != null) {
      wantMd5 = await _fetchDeclaredMd5(md5Url);
    }
    final dir = _cacheDir ??
        Directory(p.join(appDataDirectory().path, 'tvbox', 'jars'));
    await dir.create(recursive: true);
    final urlHash = md5.convert(utf8.encode(url)).toString();
    final name = _cacheName(urlHash, wantMd5);
    final file = File(p.join(dir.path, name));

    if (await file.exists()) {
      if (wantMd5 != null) {
        if (await _md5Of(file) == wantMd5) return file;
      } else {
        final age = _clock().difference(await file.lastModified());
        // Clock skew can put mtime in the future; Android's JarCachePolicy
        // treats that as stale (`age in 0 until 24h`), so match it here.
        if (!age.isNegative && age < const Duration(hours: 24)) return file;
      }
    }

    final client = _clientFactory();
    client.connectionTimeout ??= downloadTimeout;
    final temp = File('${file.path}.part');
    _writingParts.add(temp.path);
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(downloadTimeout);
      request.followRedirects = true;
      final response = await request.close().timeout(downloadTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw JarStagerException('下载 jar 失败（HTTP ${response.statusCode}）：$url');
      }
      final declared = response.contentLength;
      if (declared > maxBytes) {
        throw JarStagerException(
          'jar 超过 ${maxBytes ~/ (1024 * 1024)} MB，拒绝下载：$url',
        );
      }
      final sink = temp.openWrite();
      var total = 0;
      try {
        await for (final chunk in response.timeout(downloadTimeout)) {
          total += chunk.length;
          if (total > maxBytes) {
            throw JarStagerException(
              'jar 超过 ${maxBytes ~/ (1024 * 1024)} MB，拒绝下载：$url',
            );
          }
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      if (wantMd5 != null) {
        final got = await _md5Of(temp);
        if (got != wantMd5) {
          throw JarStagerException('jar 的 md5 与配置不符（$got ≠ $wantMd5）：$url');
        }
      }
      // Rename, not copy: a half-written `.part` must never be mistaken for a
      // cached jar by the next call.
      await temp.rename(file.path);
      await _pruneOldCaches(dir, urlHash, name);
      return file;
    } on JarStagerException {
      rethrow;
    } on TimeoutException {
      throw JarStagerException(
        '下载 jar 超时（${downloadTimeout.inMilliseconds}ms 没有进展）：$url',
      );
    } on Object catch (e) {
      throw JarStagerException('下载 jar 失败：$url（$e）');
    } finally {
      _writingParts.remove(temp.path);
      client.close(force: true);
      if (await temp.exists()) {
        try {
          await temp.delete();
        } on Object {
          // A leftover .part only costs disk space.
        }
      }
    }
  }

  // -- plumbing ------------------------------------------------------------

  /// Reads a declared digest from a checksum document (`…;md5;https://…`).
  ///
  /// Bounded to a few kilobytes and validated before use: a wrong document
  /// must fail with a precise message instead of turning into a checksum
  /// mismatch against the jar download.
  Future<String> _fetchDeclaredMd5(String url) async {
    final client = _clientFactory();
    client.connectionTimeout ??= downloadTimeout;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(downloadTimeout);
      request.followRedirects = true;
      final response = await request.close().timeout(downloadTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw JarStagerException(
          '读取 jar 的 md5 失败（HTTP ${response.statusCode}）：$url',
        );
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(downloadTimeout)) {
        bytes.addAll(chunk);
        if (bytes.length > JarAddress.md5DocumentMaxBytes) {
          throw JarStagerException('jar 的 md5 文件内容过长：$url');
        }
      }
      try {
        return JarAddress.parseMd5Document(
          utf8.decode(bytes, allowMalformed: true),
        );
      } on FormatException catch (e) {
        throw JarStagerException('${e.message}：$url');
      }
    } on JarStagerException {
      rethrow;
    } on Object catch (e) {
      throw JarStagerException('读取 jar 的 md5 失败：$url（$e）');
    } finally {
      client.close(force: true);
    }
  }

  /// Cache file name for a remote jar. A declared md5 (directly or resolved
  /// from a checksum URL) is part of the name, so a changed digest is a
  /// different file even when the URL is unchanged; a hit is then verified
  /// against the bytes by [_download].
  static String _cacheName(String urlHash, String? wantMd5) {
    if (wantMd5 == null) return 'remote_$urlHash.jar';
    return 'remote_${urlHash}_$wantMd5.jar';
  }

  /// Hex md5 of [file]'s current bytes, streamed so a large jar is not read
  /// into memory in one piece.
  Future<String> _md5Of(File file) async =>
      (await md5.bind(file.openRead()).first).toString();

  /// Best-effort removal of older cached versions (and abandoned `.part`
  /// files) of the same URL after a fresh download. Failures are ignored: an
  /// old cache file only costs disk.
  Future<void> _pruneOldCaches(
    Directory dir,
    String urlHash,
    String keepName,
  ) async {
    final prefix = 'remote_$urlHash';
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name == keepName) continue;
        final isJar = name.endsWith('.jar');
        final isPart = name.endsWith('.jar.part');
        if (!isJar && !isPart) continue;
        if (!name.startsWith(prefix) || name.length <= prefix.length) continue;
        final next = name[prefix.length];
        if (next != '_' && next != '.') continue;
        if (_writingParts.contains(entity.path)) continue;
        try {
          await entity.delete();
        } on Object {
          // Another process may still have it open; try again next time.
        }
      }
    } on Object {
      // Listing the cache dir is best-effort.
    }
  }

  Future<String> _keyFor(File file) async {
    final stat = await file.stat();
    final seed = '${file.path}|${stat.size}|'
        '${stat.modified.millisecondsSinceEpoch}';
    return md5.convert(utf8.encode(seed)).toString();
  }

  Future<String> _sh(String command) =>
      _run(['shell', command], '在兼容环境里执行命令');

  Future<String> _run(List<String> args, String what) async {
    try {
      return await _adb(args);
    } on JarStagerException {
      rethrow;
    } on Object catch (e) {
      throw JarStagerException('$what失败：$e');
    }
  }

  /// Single-quotes for the guest shell. Guest paths are hex, so this only
  /// matters for the error messages that echo a local path back.
  static String _q(String value) => "'${value.replaceAll("'", r"'\''")}'";
}
