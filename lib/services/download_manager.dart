import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart' as pc;
import 'package:shared_preferences/shared_preferences.dart';

import 'local_script_store.dart' show appDataRoot;

/// 缓存任务状态（对应安卓原版「缓存」页的下载队列）。
enum DownloadStatus { queued, downloading, paused, completed, failed }

/// 一条缓存任务：一部剧的一集。直链（mp4/flv/ts 等）或 HLS（m3u8 → 合并的 .ts）。
class DownloadTask {
  DownloadTask({
    required this.id,
    required this.title,
    required this.episode,
    required this.url,
    required this.filePath,
    this.headers = const {},
    this.status = DownloadStatus.queued,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.segmentsDone = 0,
    this.segmentsTotal = 0,
    this.isHls = false,
    this.error,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String episode;
  final String url;
  final Map<String, String> headers;

  /// 最终文件绝对路径（直链保留原扩展名；HLS 为 .ts）。
  final String filePath;
  final int createdAt;
  bool isHls;
  DownloadStatus status;
  int receivedBytes;
  int totalBytes;
  int segmentsDone;
  int segmentsTotal;
  String? error;

  /// 0..1；HLS 按分片计数，直链按字节（未知总长时返回 null 表示不确定）。
  double? get progress {
    if (isHls && segmentsTotal > 0) {
      return (segmentsDone / segmentsTotal).clamp(0.0, 1.0);
    }
    if (totalBytes > 0) {
      return (receivedBytes / totalBytes).clamp(0.0, 1.0);
    }
    return status == DownloadStatus.completed ? 1.0 : null;
  }

  bool get isActive =>
      status == DownloadStatus.queued || status == DownloadStatus.downloading;

  bool get isDone => status == DownloadStatus.completed;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'episode': episode,
    'url': url,
    'filePath': filePath,
    'headers': headers,
    'status': status.name,
    'receivedBytes': receivedBytes,
    'totalBytes': totalBytes,
    'segmentsDone': segmentsDone,
    'segmentsTotal': segmentsTotal,
    'isHls': isHls,
    'error': error,
    'createdAt': createdAt,
  };

  static DownloadTask? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final filePath = json['filePath'];
    if (id is! String || id.isEmpty || filePath is! String) return null;
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        if (entry.key is String && entry.value is String) {
          headers['${entry.key}'] = '${entry.value}';
        }
      }
    }
    var status = DownloadStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => DownloadStatus.paused,
    );
    // 上次进程退出时正在下载的任务无法继续旧连接，按暂停恢复给用户。
    if (status == DownloadStatus.downloading) status = DownloadStatus.paused;
    int intOf(Object? value) => value is num ? value.toInt() : 0;
    return DownloadTask(
      id: id,
      title: '${json['title'] ?? ''}',
      episode: '${json['episode'] ?? ''}',
      url: '${json['url'] ?? ''}',
      filePath: filePath,
      headers: headers,
      status: status,
      receivedBytes: intOf(json['receivedBytes']),
      totalBytes: intOf(json['totalBytes']),
      segmentsDone: intOf(json['segmentsDone']),
      segmentsTotal: intOf(json['segmentsTotal']),
      isHls: json['isHls'] == true,
      error: json['error'] is String ? json['error'] as String : null,
      createdAt: intOf(json['createdAt']),
    );
  }
}

/// 全局下载/缓存管理器：持久化任务队列，顺序下载，支持直链与 HLS。
class DownloadManager extends ChangeNotifier {
  DownloadManager._();

  static final DownloadManager instance = DownloadManager._();

  static const _prefsKey = 'flutter.arcaneDownloads';

  /// 测试缝：临时目录，绝不写真实缓存目录。
  @visibleForTesting
  static Directory? overrideDirectory;

  final List<DownloadTask> _tasks = [];
  final Map<String, HttpClient> _clients = {};
  bool _onlyWifi = false;
  bool _loaded = false;
  Future<void>? _loading;
  final Set<String> _activeIds = <String>{};
  int _concurrency = 1;
  bool _removed = false;
  int _counter = 0;
  int _lastNotifyMs = 0;
  Timer? _saveTimer;
  SharedPreferences? _prefs;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  bool get onlyWifi => _onlyWifi;
  int get concurrency => _concurrency;
  bool get loaded => _loaded;

  Directory get directory =>
      overrideDirectory ?? Directory(p.join(appDataRoot(), 'downloads'));

  DownloadTask? taskById(String id) {
    for (final task in _tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _onlyWifi = decoded['wifiOnly'] == true;
          final rawConcurrency = decoded['concurrency'];
          if (rawConcurrency is num) {
            _concurrency = rawConcurrency.toInt().clamp(1, 3);
          }
          final rawTasks = decoded['tasks'];
          if (rawTasks is List) {
            for (final item in rawTasks) {
              if (item is Map) {
                final task = DownloadTask.fromJson(
                  Map<String, dynamic>.from(item),
                );
                if (task != null) _tasks.add(task);
              }
            }
          }
        }
      }
    } on Object {
      // 旧数据/插件异常不影响应用启动。
    }
    _loaded = true;
    notifyListeners();
    _kick();
  }

  Future<void> setOnlyWifi(bool value) async {
    await ensureLoaded();
    if (_onlyWifi == value) return;
    _onlyWifi = value;
    notifyListeners();
    unawaited(flush());
  }

  /// 同时下载的任务数（1～3，默认 1 保持串行）；修改后立即调度排队任务并落盘。
  Future<void> setConcurrency(int value) async {
    await ensureLoaded();
    final next = value.clamp(1, 3);
    if (_concurrency == next) return;
    _concurrency = next;
    notifyListeners();
    _kick();
    unawaited(flush());
  }

  /// 清理所有已完成任务及其本地文件；未完成/失败/暂停的任务保留。
  Future<void> clearCompleted() async {
    await ensureLoaded();
    final ids = [
      for (final task in _tasks)
        if (task.status == DownloadStatus.completed) task.id,
    ];
    for (final id in ids) {
      await remove(id);
    }
  }

  Future<DownloadTask> enqueue({
    required String title,
    required String episode,
    required String url,
    Map<String, String> headers = const {},
    String? extHint,
  }) async {
    await ensureLoaded();
    final now = DateTime.now();
    final id = '${now.microsecondsSinceEpoch}-${_counter++}';
    final hls = _looksLikeHls(url, extHint);
    final ext = hls ? '.ts' : _extensionOf(url, extHint);
    final dir = directory;
    try {
      await dir.create(recursive: true);
    } on Object {
      // 目录创建失败时下载阶段会给出真实错误。
    }
    final safe = _safeFileName('${title.isEmpty ? '视频' : title} - ${episode.isEmpty ? '正片' : episode}');
    final filePath = p.join(
      dir.path,
      '${safe.length > 70 ? safe.substring(0, 70) : safe}_${id.split('-').last}$ext',
    );
    final task = DownloadTask(
      id: id,
      title: title,
      episode: episode,
      url: url,
      filePath: filePath,
      headers: Map<String, String>.unmodifiable(headers),
      isHls: hls,
      createdAt: now.millisecondsSinceEpoch,
    );
    _tasks.add(task);
    notifyListeners();
    _scheduleSave();
    _kick();
    return task;
  }

  Future<void> pause(String id) async {
    final task = taskById(id);
    if (task == null) return;
    if (task.status == DownloadStatus.completed ||
        task.status == DownloadStatus.paused) {
      return;
    }
    task.status = DownloadStatus.paused;
    task.error = null;
    _clients.remove(id)?.close(force: true);
    notifyListeners();
    _scheduleSave();
  }

  Future<void> resume(String id) async {
    final task = taskById(id);
    if (task == null) return;
    if (task.status == DownloadStatus.completed ||
        task.status == DownloadStatus.downloading ||
        task.status == DownloadStatus.queued) {
      return;
    }
    task.status = DownloadStatus.queued;
    task.error = null;
    notifyListeners();
    _scheduleSave();
    _kick();
  }

  Future<void> retry(String id) => resume(id);

  Future<void> remove(String id) async {
    final task = taskById(id);
    if (task == null) return;
    _clients.remove(id)?.close(force: true);
    task.status = DownloadStatus.paused;
    _tasks.remove(task);
    notifyListeners();
    _scheduleSave();
    for (final path in [
      task.filePath,
      '${task.filePath}.part',
      '${task.filePath}.m3u8',
    ]) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } on Object {
        // 删除失败不阻塞移除任务本身。
      }
    }
  }

  void _kick() {
    if (_removed) return;
    while (_activeIds.length < _concurrency) {
      DownloadTask? next;
      for (final task in _tasks) {
        if (task.status == DownloadStatus.queued &&
            !_activeIds.contains(task.id)) {
          next = task;
          break;
        }
      }
      if (next == null) return;
      final task = next;
      _activeIds.add(task.id);
      unawaited(
        _run(task).whenComplete(() {
          _activeIds.remove(task.id);
          _kick();
        }),
      );
    }
  }

  Future<void> _run(DownloadTask task) async {
    if (_removed) return;
    if (!await _networkAllowed()) {
      if (task.status == DownloadStatus.queued) {
        task.status = DownloadStatus.paused;
        task.error = '仅 WiFi 下载：当前是移动网络，已暂停';
        notifyListeners();
        _scheduleSave();
      }
      return;
    }
    task.status = DownloadStatus.downloading;
    task.error = null;
    notifyListeners();
    _scheduleSave();
    try {
      if (task.isHls) {
        await _runHls(task);
      } else {
        await _runDirect(task);
      }
      if (_tasks.contains(task) && task.status != DownloadStatus.paused) {
        task.status = DownloadStatus.completed;
        task.error = null;
        task.receivedBytes = task.totalBytes > 0
            ? task.totalBytes
            : task.receivedBytes;
        notifyListeners();
        _scheduleSave();
      }
    } on Object catch (error) {
      if (task.status != DownloadStatus.paused &&
          _tasks.contains(task) &&
          !_removed) {
        task.status = DownloadStatus.failed;
        task.error = _friendlyError(error);
        notifyListeners();
        _scheduleSave();
      }
    } finally {
      _clients.remove(task.id)?.close(force: true);
    }
  }

  Future<bool> _networkAllowed() async {
    if (!_onlyWifi) return true;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final names = interfaces.map((i) => i.name.toLowerCase()).toList();
      final wifi = names.any(
        (name) =>
            name.startsWith('en') ||
            name.startsWith('wlan') ||
            name.startsWith('wifi'),
      );
      if (wifi) return true;
      final cellular = names.any(
        (name) =>
            name.startsWith('pdp_ip') ||
            name.startsWith('rmnet') ||
            name.startsWith('ccmni') ||
            name.startsWith('wwan'),
      );
      // 有线/未知网络不拦截；明确只有蜂窝时才暂停。
      return !cellular;
    } on Object {
      return true;
    }
  }

  Future<void> _runDirect(DownloadTask task) async {
    final dest = File(task.filePath);
    final part = File('${task.filePath}.part');
    await dest.parent.create(recursive: true);
    var existing = 0;
    if (await part.exists()) {
      existing = await part.length();
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 15);
    _clients[task.id] = client;
    final req = await client.getUrl(Uri.parse(task.url));
    req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    for (final entry in task.headers.entries) {
      try {
        req.headers.set(entry.key, entry.value);
      } on Object {
        // 忽略 Dart 不允许设置的头部。
      }
    }
    if (existing > 0) {
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$existing-');
    }
    final response = await req.close().timeout(const Duration(seconds: 30));
    if (response.statusCode == 416 && existing > 0) {
      // 服务端认为已有字节已到最后：按完成处理。
      await response.drain<void>();
      await part.rename(dest.path);
      task.receivedBytes = existing;
      task.totalBytes = existing;
      return;
    }
    if (response.statusCode == 206 && existing > 0) {
      task.receivedBytes = existing;
      // 总长 = Range 起点 + 本次 contentLength。
      final contentLength = response.contentLength;
      if (contentLength > 0) task.totalBytes = existing + contentLength;
    } else if (response.statusCode == 200) {
      // 不支持续传：从头写。
      existing = 0;
      task.receivedBytes = 0;
      task.totalBytes = response.contentLength;
    } else {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    final sink = part.openWrite(
      mode: existing > 0 ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 25))) {
        if (task.status != DownloadStatus.downloading ||
            !_tasks.contains(task)) {
          break;
        }
        sink.add(chunk);
        task.receivedBytes += chunk.length;
        _notifyThrottled();
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    if (task.status == DownloadStatus.paused || !_tasks.contains(task)) {
      _scheduleSave();
      return;
    }
    await part.rename(dest.path);
    task.totalBytes = task.receivedBytes;
    _notifyThrottled(force: true);
  }

  Future<void> _runHls(DownloadTask task) async {
    final part = File('${task.filePath}.part');
    final playlistFile = File('${task.filePath}.m3u8');
    await part.parent.create(recursive: true);
    var playlistText = '';
    Uri playlistUri = Uri.parse(task.url);
    if (await playlistFile.exists()) {
      try {
        playlistText = await playlistFile.readAsString();
      } on Object {
        playlistText = '';
      }
    }
    if (playlistText.trim().isEmpty) {
      final fetched = await _fetchText(task, playlistUri);
      playlistText = fetched.text;
      playlistUri = fetched.uri;
      var lines = _parseMasterVariants(playlistText);
      if (lines.isNotEmpty) {
        lines.sort((a, b) => b.$1.compareTo(a.$1));
        playlistUri = playlistUri.resolve(lines.first.$2);
        final media = await _fetchText(task, playlistUri);
        playlistText = media.text;
        playlistUri = media.uri;
      }
      await playlistFile.writeAsString(playlistText);
    } else {
      // 已经有快照时仍先判断主列表。
      final variants = _parseMasterVariants(playlistText);
      if (variants.isNotEmpty) {
        variants.sort((a, b) => b.$1.compareTo(a.$1));
        playlistUri = playlistUri.resolve(variants.first.$2);
        final media = await _fetchText(task, playlistUri);
        playlistText = media.text;
        playlistUri = media.uri;
        await playlistFile.writeAsString(playlistText);
      }
    }
    if (playlistText.contains('#EXT-X-MAP:')) {
      throw const FormatException('暂不支持分段式（fMP4）缓存，请换普通视频线路');
    }
    final parsed = _parseMediaPlaylist(playlistText, playlistUri);
    if (parsed.segments.isEmpty) {
      throw const FormatException('播放列表里没有可下载的视频分片');
    }
    task.isHls = true;
    task.segmentsTotal = parsed.segments.length;
    var done = task.segmentsDone.clamp(0, parsed.segments.length);
    if (!await part.exists()) {
      done = 0;
    } else if (done == 0) {
      // 快照存在但还没有写入分片：清空残留。
      await part.writeAsBytes(const [], flush: true);
    }
    task.segmentsDone = done;
    task.totalBytes = parsed.segments.length;
    task.receivedBytes = done;
    notifyListeners();
    final keyCache = <String, Uint8List>{};
    for (var i = done; i < parsed.segments.length; i++) {
      if (task.status != DownloadStatus.downloading ||
          !_tasks.contains(task)) {
        _scheduleSave();
        return;
      }
      final segment = parsed.segments[i];
      var bytes = await _fetchBytes(task, segment.uri);
      if (segment.keyUri != null) {
        final keyUri = segment.keyUri!;
        var key = keyCache[keyUri];
        if (key == null) {
          key = await _fetchBytes(task, Uri.parse(keyUri));
          if (key.length != 16) {
            throw const FormatException('加密视频的密钥长度不是 16 字节');
          }
          keyCache[keyUri] = key;
        }
        bytes = _aes128Decrypt(bytes, key, segment.iv);
      }
      if (task.status != DownloadStatus.downloading ||
          !_tasks.contains(task)) {
        _scheduleSave();
        return;
      }
      await part.writeAsBytes(bytes, mode: FileMode.append, flush: true);
      task.segmentsDone = i + 1;
      task.receivedBytes = task.segmentsDone;
      _notifyThrottled(force: true);
      _scheduleSave();
    }
    await part.rename(task.filePath);
    task.totalBytes = parsed.segments.length;
    task.receivedBytes = parsed.segments.length;
  }

  Future<({String text, Uri uri})> _fetchText(
    DownloadTask task,
    Uri uri,
  ) async {
    final bytes = await _fetchBytes(task, uri);
    return (text: utf8.decode(bytes, allowMalformed: true), uri: uri);
  }

  Future<Uint8List> _fetchBytes(DownloadTask task, Uri uri) async {
    final client = _clients[task.id] ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 15);
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    for (final entry in task.headers.entries) {
      try {
        req.headers.set(entry.key, entry.value);
      } on Object {
        // 忽略不允许的头部。
      }
    }
    final response = await req.close().timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 25))) {
      if (task.status != DownloadStatus.downloading ||
          !_tasks.contains(task)) {
        break;
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  void _notifyThrottled({bool force = false}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - _lastNotifyMs < 180) return;
    _lastNotifyMs = now;
    notifyListeners();
  }

  void _scheduleSave() {
    if (_saveTimer != null) return;
    _saveTimer = Timer(const Duration(seconds: 1), () {
      _saveTimer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'v': 2,
          'wifiOnly': _onlyWifi,
          'concurrency': _concurrency,
          'tasks': [for (final task in _tasks) task.toJson()],
        }),
      );
    } on Object {
      // 持久化失败不影响内存队列。
    }
  }

  @override
  void dispose() {
    _removed = true;
    _saveTimer?.cancel();
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
    super.dispose();
  }

  /// 测试用：清空内存、临时目录与持久化状态。
  @visibleForTesting
  Future<void> resetForTests({Directory? directory}) async {
    _saveTimer?.cancel();
    _saveTimer = null;
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
    _tasks.clear();
    _removed = false;
    _activeIds.clear();
    _concurrency = 1;
    _loaded = true;
    _loading = null;
    _prefs = null;
    _onlyWifi = false;
    overrideDirectory = directory;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      await prefs.remove(_prefsKey);
    } on Object {
      // 未初始化插件时忽略。
    }
  }

  /// 测试用：重新从持久化区载入任务，验证重启后的队列恢复。
  @visibleForTesting
  Future<void> reloadForTests() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
    _tasks.clear();
    _activeIds.clear();
    _removed = false;
    _loaded = false;
    _loading = null;
    await ensureLoaded();
  }
}

String _friendlyError(Object error) {
  if (error is FormatException) return error.message;
  if (error is HttpException) return '下载失败：${error.message}';
  if (error is SocketException) return '网络连接失败，请检查网络后重试';
  if (error is TimeoutException) return '下载超时，请检查网络后重试';
  final text = '$error';
  if (text.contains('Connection closed') || text.contains('Connection reset')) {
    return '下载连接中断，可点继续重试';
  }
  return '下载失败：$text';
}

bool _looksLikeHls(String url, String? extHint) {
  final hint = (extHint ?? '').toLowerCase();
  if (hint == '.m3u8') return true;
  final uri = Uri.tryParse(url);
  final path = (uri?.path ?? url).toLowerCase();
  return path.endsWith('.m3u8');
}

String _extensionOf(String url, String? extHint) {
  final hint = (extHint ?? '').trim().toLowerCase();
  if (hint.startsWith('.') && hint.length <= 6 && !hint.contains('/')) {
    return hint;
  }
  final uri = Uri.tryParse(url);
  final ext = p.extension(uri?.path ?? url).toLowerCase();
  if (ext == '.m3u8') return '.ts';
  if (RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(ext)) return ext;
  return '.mp4';
}

String _safeFileName(String input) =>
    input.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();

List<(int, String)> _parseMasterVariants(String text) {
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  if (!lines.any((line) => line.startsWith('#EXT-X-STREAM-INF'))) return const [];
  final out = <(int, String)>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final attrs = _parseAttributes(line.substring('#EXT-X-STREAM-INF:'.length));
    final bandwidth = int.tryParse(attrs['BANDWIDTH'] ?? '') ?? 0;
    for (var j = i + 1; j < lines.length; j++) {
      final candidate = lines[j].trim();
      if (candidate.isEmpty) continue;
      if (candidate.startsWith('#')) break;
      out.add((bandwidth, candidate));
      i = j;
      break;
    }
  }
  return out;
}

class _HlsSegment {
  _HlsSegment(this.uri, this.keyUri, this.iv);
  final Uri uri;
  final String? keyUri;
  final Uint8List iv;
}

class _ParsedMediaPlaylist {
  _ParsedMediaPlaylist(this.segments);
  final List<_HlsSegment> segments;
}

_ParsedMediaPlaylist _parseMediaPlaylist(String text, Uri base) {
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  var mediaSequence = 0;
  String? currentKeyUri;
  Uint8List? currentExplicitIv;
  String? pendingKeyIv;
  var pendingKey = false;
  final segments = <_HlsSegment>[];
  var expectSegment = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
      mediaSequence = int.tryParse(
            line.substring('#EXT-X-MEDIA-SEQUENCE:'.length).trim(),
          ) ??
          0;
      continue;
    }
    if (line.startsWith('#EXT-X-KEY:')) {
      final attrs = _parseAttributes(line.substring('#EXT-X-KEY:'.length));
      final method = (attrs['METHOD'] ?? 'NONE').toUpperCase();
      if (method == 'NONE') {
        currentKeyUri = null;
        currentExplicitIv = null;
      } else if (method == 'AES-128') {
        final uri = attrs['URI'];
        if (uri == null || uri.isEmpty) {
          throw const FormatException('加密视频缺少密钥地址');
        }
        currentKeyUri = base.resolve(uri).toString();
        pendingKey = true;
        pendingKeyIv = attrs['IV'];
      } else {
        throw FormatException('暂不支持这种加密方式（$method）');
      }
      continue;
    }
    if (line.startsWith('#EXTINF:')) {
      expectSegment = true;
      continue;
    }
    if (line.startsWith('#')) continue;
    if (!expectSegment) continue;
    expectSegment = false;
    final seq = mediaSequence + segments.length;
    if (pendingKey) {
      currentExplicitIv = pendingKeyIv != null
          ? _parseIv(pendingKeyIv)
          : null;
      pendingKey = false;
      pendingKeyIv = null;
    }
    segments.add(
      _HlsSegment(
        base.resolve(line),
        currentKeyUri,
        currentExplicitIv ?? _sequenceIv(seq),
      ),
    );
  }
  return _ParsedMediaPlaylist(segments);
}

Map<String, String> _parseAttributes(String input) {
  final result = <String, String>{};
  final regex = RegExp(r'([A-Z0-9-]+)=("([^"]*)"|[^,]*)');
  for (final match in regex.allMatches(input)) {
    final key = match.group(1);
    if (key == null) continue;
    final raw = match.group(2) ?? '';
    result[key] = raw.startsWith('"') && raw.endsWith('"') && raw.length >= 2
        ? raw.substring(1, raw.length - 1)
        : raw;
  }
  return result;
}

Uint8List _sequenceIv(int sequence) {
  final out = Uint8List(16);
  var value = sequence;
  for (var i = 15; i >= 8; i--) {
    out[i] = value & 0xff;
    value >>= 8;
  }
  return out;
}

Uint8List _parseIv(String text) {
  var hex = text.trim();
  if (hex.toLowerCase().startsWith('0x')) hex = hex.substring(2);
  if (hex.length.isOdd) hex = '0$hex';
  if (hex.length > 32) hex = hex.substring(hex.length - 32);
  final out = Uint8List(16);
  for (var i = 0; i < hex.length ~/ 2; i++) {
    out[16 - hex.length ~/ 2 + i] = int.parse(
      hex.substring(i * 2, i * 2 + 2),
      radix: 16,
    );
  }
  return out;
}

Uint8List _aes128Decrypt(Uint8List data, Uint8List key, Uint8List iv) {
  if (data.isEmpty || data.length % 16 != 0) {
    throw const FormatException('加密视频分片长度异常');
  }
  final cipher = pc.CBCBlockCipher(pc.AESEngine())
    ..init(false, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(data.length);
  for (var offset = 0; offset < data.length; offset += 16) {
    cipher.processBlock(data, offset, out, offset);
  }
  final pad = out.last;
  if (pad < 1 || pad > 16 || pad > out.length) {
    throw const FormatException('加密视频分片解密失败');
  }
  for (var i = out.length - pad; i < out.length; i++) {
    if (out[i] != pad) {
      throw const FormatException('加密视频分片解密失败');
    }
  }
  return Uint8List.sublistView(out, 0, out.length - pad);
}
