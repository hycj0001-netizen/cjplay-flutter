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
    this.pausedByNetwork = false,
    this.retryCount = 0,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String episode;
  final String url;
  final Map<String, String> headers;

  /// 最终文件绝对路径（直链保留原扩展名；HLS 为 .ts）。
  /// 可变：m3u8 解析出 EXT-X-MAP（fMP4）时扩展名要从 .ts 换成 .mp4。
  String filePath;
  final int createdAt;
  bool isHls;
  DownloadStatus status;
  int receivedBytes;
  int totalBytes;
  int segmentsDone;
  int segmentsTotal;
  String? error;

  /// 由「仅 WiFi」自动暂停（切到移动网络），切回无线网时应自动恢复；
  /// 用户手动暂停的任务保持 pausedByNetwork=false，不会被自动拉起。
  bool pausedByNetwork;

  /// 已自动重试过几次。落盘后重启仍保留，避免死循环重试把流量烧光。
  int retryCount;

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
    'pausedByNetwork': pausedByNetwork,
    'retryCount': retryCount,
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
      pausedByNetwork: json['pausedByNetwork'] == true,
      retryCount: intOf(json['retryCount']),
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

  /// 测试缝：网络类型判定。返回 true 表示当前允许下载（无线/有线），false
  /// 表示只有移动网络。真实环境走 [NetworkInterface.list]，测试里直接注入。
  @visibleForTesting
  static bool Function()? networkProbeOverride;

  final List<DownloadTask> _tasks = [];
  final Map<String, HttpClient> _clients = {};
  bool _onlyWifi = false;
  bool _loaded = false;
  Future<void>? _loading;
  final Set<String> _activeIds = <String>{};
  /// 每个任务当前那一轮 `_run` 的代号。旧的 `_run` 结束时会带着过期代号回来，
  /// 不能让它把新一轮占用的槽位删掉（切网暂停/续传会同时存在两轮）。
  final Map<String, int> _activeGenerations = <String, int>{};
  int _generation = 0;
  int _concurrency = 1;
  /// 限速（KB/s）。0 表示不限速。真实生效：下载循环按这个速率节流。
  int _speedLimitKbps = 0;

  /// 失败后是否自动重试。默认开；关掉后失败立即停在 failed，由用户手动继续。
  /// 流量敏感、或用计费网络时用户会想关掉它，所以做成真实开关而不是写死。
  bool _autoRetry = true;
  bool _removed = false;
  int _counter = 0;
  int _lastNotifyMs = 0;
  Timer? _saveTimer;

  /// 测速样本：任务 id → 最近几次 (时刻毫秒, 已下载字节)。只保留 4 秒窗口，
  /// 用来算真实速度与剩余时间；不落盘，重启后重新采样。
  final Map<String, List<({int ms, int bytes})>> _speedSamples = {};
  static const _speedWindowMs = 4000;
  Timer? _wifiTimer;
  SharedPreferences? _prefs;
  bool? _lastWifiOk;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  bool get onlyWifi => _onlyWifi;
  int get concurrency => _concurrency;
  int get speedLimitKbps => _speedLimitKbps;
  bool get autoRetry => _autoRetry;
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
          final rawLimit = decoded['speedLimitKbps'];
          if (rawLimit is num) {
            _speedLimitKbps = rawLimit.toInt().clamp(0, 102400);
          }
          // 缺字段（老版本存档）按默认「开」处理。
          _autoRetry = decoded['autoRetry'] != false;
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
    if (_onlyWifi) _startWifiWatch();
    notifyListeners();
    _kick();
  }

  Future<void> setOnlyWifi(bool value) async {
    await ensureLoaded();
    if (_onlyWifi == value) return;
    _onlyWifi = value;
    if (_onlyWifi) {
      _startWifiWatch();
    } else {
      _stopWifiWatch();
      // 关掉“仅 WiFi”后，被网络自动暂停的任务应立即恢复。
      for (final task in _tasks) {
        if (task.pausedByNetwork) {
          task.pausedByNetwork = false;
          task.status = DownloadStatus.queued;
          task.error = null;
        }
      }
      _kick();
    }
    notifyListeners();
    unawaited(flush());
  }

  /// 仅 WiFi 的实时监听：每 4 秒确认一次网络类型。切到蜂窝时把正在下载的
  /// 任务标成「网络暂停」并断开连接；切回无线时只恢复这些网络暂停的任务，
  /// 用户手动暂停的保持不动。
  void _startWifiWatch() {
    if (_wifiTimer != null) return;
    _lastWifiOk = null;
    _wifiTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      unawaited(_checkWifiAndAct());
    });
    unawaited(_checkWifiAndAct());
  }

  void _stopWifiWatch() {
    _wifiTimer?.cancel();
    _wifiTimer = null;
    _lastWifiOk = null;
  }

  Future<void> _checkWifiAndAct() async {
    if (_removed || !_onlyWifi) return;
    final allowed = await _networkAllowed();
    if (_removed || !_onlyWifi) return;
    final previous = _lastWifiOk;
    _lastWifiOk = allowed;
    if (allowed == previous) return;
    if (!allowed) {
      var changed = false;
      for (final task in _tasks) {
        if (task.status == DownloadStatus.downloading ||
            task.status == DownloadStatus.queued) {
          task.status = DownloadStatus.paused;
          task.pausedByNetwork = true;
          task.error = '仅 WiFi 下载：网络已切到移动数据，已自动暂停';
          _clients.remove(task.id)?.close(force: true);
          changed = true;
        }
      }
      if (changed) {
        notifyListeners();
        _scheduleSave();
      }
      return;
    }
    var resumed = false;
    for (final task in _tasks) {
      if (task.pausedByNetwork) {
        task.pausedByNetwork = false;
        task.status = DownloadStatus.queued;
        task.error = null;
        resumed = true;
      }
    }
    if (resumed) {
      notifyListeners();
      _scheduleSave();
      _kick();
    }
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

  /// 打开/关闭失败自动重试。关掉时正在等待的那批重试也一并取消，
  /// 免得多等一轮才停。
  Future<void> setAutoRetry(bool value) async {
    await ensureLoaded();
    if (_autoRetry == value) return;
    _autoRetry = value;
    if (!value) {
      for (final timer in _retryTimers.values) {
        timer.cancel();
      }
      _retryTimers.clear();
      for (final task in _tasks) {
        if (task.status == DownloadStatus.queued && task.retryCount > 0) {
          task.status = DownloadStatus.failed;
          task.error = '${task.error ?? '下载失败'}（已关闭自动重试）';
        }
      }
    }
    notifyListeners();
    unawaited(flush());
  }

  /// 限速（KB/s），0 = 不限速。改完立刻对后续写入的字节生效。
  Future<void> setSpeedLimitKbps(int value) async {
    await ensureLoaded();
    final next = value.clamp(0, 102400);
    if (_speedLimitKbps == next) return;
    _speedLimitKbps = next;
    // 换档从新窗口起算，不继承上一档的累计量与计时。
    _throttleWindowBytes = 0;
    _throttleWindowStartMs = 0;
    notifyListeners();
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

  /// 已完成缓存的真实占用：直接读磁盘上成品文件的大小，不拿任务里的
  /// 字节字段估算（HLS 记的是分片数，直链中途失败时字段也会偏大）。
  Future<({int files, int bytes})> completedStats() async {
    await ensureLoaded();
    var files = 0;
    var bytes = 0;
    for (final task in _tasks) {
      if (task.status != DownloadStatus.completed) continue;
      try {
        final file = File(task.filePath);
        if (!await file.exists()) continue;
        files++;
        bytes += await file.length();
      } on Object {
        // 读不到大小的文件不计入，宁少不多。
      }
    }
    return (files: files, bytes: bytes);
  }

  /// 同一地址只保留一条任务。
  ///
  /// 详情页反复点同一集的「下载」、或从下载弹框里重复勾选，都会带着同一个
  /// 流地址再进一次。以前每次都新建任务，结果是队列里躺着几条同源任务：
  /// 并发被它们占满、同一文件被重复下载，删除时还要一条条清。
  ///
  /// 命中已有任务时直接把它返回（已完成的就是已缓存），不新建、不重复排队。
  DownloadTask? taskByUrl(String url) {
    for (final task in _tasks) {
      if (task.url == url) return task;
    }
    return null;
  }

  Future<DownloadTask> enqueue({
    required String title,
    required String episode,
    required String url,
    Map<String, String> headers = const {},
    String? extHint,
  }) async {
    await ensureLoaded();
    final existing = taskByUrl(url);
    if (existing != null) return existing;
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
    task.pausedByNetwork = false;
    _cancelRetry(id);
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
    task.pausedByNetwork = false;
    // 手动继续等于用户重新给机会：重试计数归零。
    task.retryCount = 0;
    _cancelRetry(id);
    notifyListeners();
    _scheduleSave();
    _kick();
  }

  Future<void> retry(String id) => resume(id);

  /// 全部暂停：把正在下载与排队中的任务都停下（已完成/失败的不动）。
  Future<void> pauseAll() async {
    await ensureLoaded();
    var changed = false;
    for (final task in _tasks) {
      if (task.status == DownloadStatus.downloading ||
          task.status == DownloadStatus.queued) {
        task.status = DownloadStatus.paused;
        task.error = null;
        task.pausedByNetwork = false;
        _cancelRetry(task.id);
        _clients.remove(task.id)?.close(force: true);
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    _scheduleSave();
  }

  /// 全部继续：把所有暂停/失败的任务重新排队（按并发上限调度）。
  Future<void> resumeAll() async {
    await ensureLoaded();
    var changed = false;
    for (final task in _tasks) {
      if (task.status == DownloadStatus.paused ||
          task.status == DownloadStatus.failed) {
        task.status = DownloadStatus.queued;
        task.error = null;
        task.pausedByNetwork = false;
        task.retryCount = 0;
        _cancelRetry(task.id);
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    _scheduleSave();
    _kick();
  }

  Future<void> remove(String id) async {
    final task = taskById(id);
    if (task == null) return;
    _cancelRetry(id);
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
    // 被暂停/网络切走的任务不会继续收数据，但它的 `_run` 可能还挂在一次
    // 读超时上（最长 25 秒）。先按状态把这类「占着槽位却不在下载」的 id
    // 清掉，否则续传会一直排在队列里不动。
    _activeIds.removeWhere((id) {
      final task = taskById(id);
      return task == null || task.status != DownloadStatus.downloading;
    });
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
      final generation = ++_generation;
      _activeGenerations[task.id] = generation;
      unawaited(
        _run(task, generation).whenComplete(() {
          if (_activeGenerations[task.id] == generation) {
            _activeGenerations.remove(task.id);
            _activeIds.remove(task.id);
          }
          _kick();
        }),
      );
    }
  }

  /// 自动重试上限。3 次足够扛过常见抖动，又不至于把坏链一直挂着烧流量。
  /// 公开给 UI 用：缓存页的「等待重试 k/N」要和这里同一个数，不能各写一份。
  static const maxAutoRetries = 3;
  static const _maxAutoRetries = maxAutoRetries;

  /// 每个任务的重试定时器；暂停/删除/销毁时都要取消，否则会把已停的
  /// 任务又拉起来。
  final Map<String, Timer> _retryTimers = {};

  /// 退避：第 1 次 2 秒、第 2 次 4 秒、第 3 次 8 秒。
  static Duration _retryDelay(int attempt) =>
      Duration(seconds: 2 * (1 << (attempt - 1).clamp(0, 3)));

  void _scheduleRetry(String id, Duration delay) {
    _retryTimers.remove(id)?.cancel();
    _retryTimers[id] = Timer(delay, () {
      _retryTimers.remove(id);
      if (_removed) return;
      final task = taskById(id);
      if (task == null) return;
      // 期间被用户暂停/删除/已完成就不该再拉起。
      if (task.status != DownloadStatus.queued) return;
      _kick();
    });
  }

  void _cancelRetry(String id) {
    _retryTimers.remove(id)?.cancel();
  }

  /// [generation] 是这一轮运行的代号：切网暂停后恢复会产生新的一轮，旧一轮
  /// 稍后从读超时里退出来时，不能覆盖新一轮的状态，也不能关掉新一轮的连接。
  Future<void> _run(DownloadTask task, int generation) async {
    bool isCurrent() => _activeGenerations[task.id] == generation;
    if (_removed) return;
    if (!await _networkAllowed()) {
      if (task.status == DownloadStatus.queued) {
        task.status = DownloadStatus.paused;
        task.pausedByNetwork = true;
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
      if (isCurrent() &&
          _tasks.contains(task) &&
          task.status != DownloadStatus.paused) {
        task.status = DownloadStatus.completed;
        task.error = null;
        task.receivedBytes = task.totalBytes > 0
            ? task.totalBytes
            : task.receivedBytes;
        notifyListeners();
        _scheduleSave();
      }
    } on Object catch (error) {
      if (isCurrent() &&
          task.status != DownloadStatus.paused &&
          _tasks.contains(task) &&
          !_removed) {
        final message = _friendlyError(error);
        // 自动重试：网络抖动、服务端 5xx、读超时这类问题重试往往就过了。
        // 但次数有限（3 次，2s/4s/8s 退避），避免坏链把流量和电量烧光；
        // 次数用完才标成失败，由用户决定手动重试。4xx（除 408/429）这类
        // 客户端错误重试也不会变好，直接判定失败，别把失败状态拖后 14 秒。
        if (_autoRetry &&
            _isRetryable(error) &&
            task.retryCount < _maxAutoRetries) {
          task.retryCount++;
          final delay = _retryDelay(task.retryCount);
          task.status = DownloadStatus.queued;
          task.error =
              '$message（${delay.inSeconds} 秒后自动重试 '
              '${task.retryCount}/$_maxAutoRetries）';
          notifyListeners();
          _scheduleSave();
          _scheduleRetry(task.id, delay);
        } else {
          task.status = DownloadStatus.failed;
          task.error = '$message（已重试 $_maxAutoRetries 次）';
          notifyListeners();
          _scheduleSave();
        }
      }
    } finally {
      // 只有最新一轮才有权关掉连接：旧一轮退出时若关掉，会把新一轮正在
      // 读的 client 一起打断（切网恢复后表现为永远停在 queued）。
      if (isCurrent()) {
        _clients.remove(task.id)?.close(force: true);
      }
    }
  }

  Future<bool> _networkAllowed() async {
    if (!_onlyWifi) return true;
    final probe = networkProbeOverride;
    if (probe != null) return probe();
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

  /// 测试用：立刻跑一次「仅 WiFi」网络检查，不必等 4 秒定时器。
  @visibleForTesting
  Future<void> checkNetworkNow() => _checkWifiAndAct();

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
        // 限速真正生效：按这块字节数应占用的时间补齐等待。
        await _throttle(chunk.length);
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
    var part = File('${task.filePath}.part');
    var playlistFile = File('${task.filePath}.m3u8');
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
    final parsed = _parseMediaPlaylist(playlistText, playlistUri);
    if (parsed.segments.isEmpty) {
      throw const FormatException('播放列表里没有可下载的视频分片');
    }
    // fMP4（EXT-X-MAP）的成品是 mp4：分片是裸 moof+mdat，必须先写初始化段
    // 才能播放。扩展名从 .ts 换成 .mp4，避免播放器按 TS 解析失败。
    final initSegment = parsed.initSegment;
    if (initSegment != null && task.filePath.endsWith('.ts')) {
      final mp4Path = '${task.filePath.substring(0, task.filePath.length - 3)}.mp4';
      task.filePath = mp4Path;
      part = File('$mp4Path.part');
      playlistFile = File('$mp4Path.m3u8');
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
    // fMP4：成品文件开头必须是初始化段。只在从零开始时写一次；续传时它已经在
    // 文件头部，不能重复追加（重复的 moov 会让整段视频解不出来）。
    if (initSegment != null && done == 0) {
      final initBytes = await _fetchBytes(
        task,
        initSegment.uri,
        rangeStart: initSegment.rangeStart,
        rangeLength: initSegment.rangeLength,
      );
      if (initBytes.isEmpty) {
        throw const FormatException('fMP4 初始化段是空的');
      }
      await part.writeAsBytes(initBytes, flush: true);
      await _throttle(initBytes.length);
    }
    final keyCache = <String, Uint8List>{};
    for (var i = done; i < parsed.segments.length; i++) {
      if (task.status != DownloadStatus.downloading ||
          !_tasks.contains(task)) {
        _scheduleSave();
        return;
      }
      final segment = parsed.segments[i];
      var bytes = await _fetchBytes(
        task,
        segment.uri,
        rangeStart: segment.rangeStart,
        rangeLength: segment.rangeLength,
      );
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
      await _throttle(bytes.length);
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

  Future<Uint8List> _fetchBytes(
    DownloadTask task,
    Uri uri, {
    int? rangeStart,
    int? rangeLength,
  }) async {
    final client = _clients[task.id] ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 15);
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    // fMP4 常把整段放进一个文件，用 Range 只取需要的那一段字节。
    if (rangeLength != null && rangeLength > 0) {
      final start = rangeStart ?? 0;
      req.headers.set(
        HttpHeaders.rangeHeader,
        'bytes=$start-${start + rangeLength - 1}',
      );
    }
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
    _recordSpeedSamples(now);
    notifyListeners();
  }

  /// 记录一次进度样本，并把窗口外的旧样本丢掉。
  void _recordSpeedSamples(int now) {
    for (final task in _tasks) {
      if (task.status != DownloadStatus.downloading) {
        _speedSamples.remove(task.id);
        continue;
      }
      final done = task.isHls ? task.segmentsDone : task.receivedBytes;
      final samples = _speedSamples.putIfAbsent(task.id, () => []);
      samples.add((ms: now, bytes: done));
      while (samples.length > 2 && now - samples.first.ms > _speedWindowMs) {
        samples.removeAt(0);
      }
    }
    // 任务已被删除的样本也清掉，避免 map 无限长大。
    final live = {for (final task in _tasks) task.id};
    _speedSamples.removeWhere((id, _) => !live.contains(id));
  }

  /// 任务的实测速度（字节/秒）。HLS 按分片数记，速度单位是分片/秒，
  /// 调用方据 [isHls] 决定怎么显示；样本不足两笔时返回 null。
  int? speedOf(String id) {
    final samples = _speedSamples[id];
    if (samples == null || samples.length < 2) return null;
    final first = samples.first;
    final last = samples.last;
    final elapsedMs = last.ms - first.ms;
    if (elapsedMs < 300) return null;
    final delta = last.bytes - first.bytes;
    if (delta <= 0) return 0;
    return ((delta * 1000) / elapsedMs).round();
  }

  /// 剩余时间（秒）：直链按字节、HLS 按分片。总长未知或速度为 0 时返回 null。
  int? etaSecondsOf(String id) {
    final task = taskById(id);
    if (task == null || task.status != DownloadStatus.downloading) return null;
    final speed = speedOf(id);
    if (speed == null || speed <= 0) return null;
    if (task.isHls) {
      if (task.segmentsTotal <= 0) return null;
      final left = task.segmentsTotal - task.segmentsDone;
      if (left <= 0) return 0;
      return (left / speed).ceil();
    }
    if (task.totalBytes <= 0) return null;
    final left = task.totalBytes - task.receivedBytes;
    if (left <= 0) return 0;
    return (left / speed).ceil();
  }

  /// 测试缝：直接喂一笔速度样本，避免测试里去凑真实网络时序。
  /// [ms] 传了就用它当采样时刻，两次连续调用才有可算的时间差。
  @visibleForTesting
  void debugRecordSpeedSampleForTests(String id, int doneBytes, {int? ms}) {
    final task = taskById(id);
    if (task == null) return;
    if (task.status != DownloadStatus.downloading) {
      // 与生产路径一致：非下载中的任务不留样本。
      _speedSamples.remove(id);
      return;
    }
    final now = ms ?? DateTime.now().millisecondsSinceEpoch;
    final samples = _speedSamples.putIfAbsent(id, () => []);
    samples.add((ms: now, bytes: doneBytes));
    while (samples.length > 2 && now - samples.first.ms > _speedWindowMs) {
      samples.removeAt(0);
    }
  }

  void _scheduleSave() {
    if (_saveTimer != null) return;
    _saveTimer = Timer(const Duration(seconds: 1), () {
      _saveTimer = null;
      unawaited(flush());
    });
  }

  /// 限速节流：按「累计字节应耗时」推进。
  ///
  /// 窗口内已写入 [bytes]，理论应耗时 `累计字节 / (限速×1024)` 毫秒；
  /// 实际耗时不足就补等差额。等待本身计入实际耗时，所以下一次调用自然
  /// 收敛，不需要再维护欠账字段。限速为 0 时直接返回，不引入任何等待。
  /// 单次最多等 1 秒，避免长任务把事件循环堵死。
  int _throttleWindowBytes = 0;
  int _throttleWindowStartMs = 0;

  Future<void> _throttle(int bytes) async {
    if (_speedLimitKbps <= 0 || bytes <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    // 距上次写入超过 1 秒（任务空转、刚换档）就重开窗口：空闲那段不该被
    // 当成攒下的带宽，否则限速会凭空放宽。
    if (_throttleWindowStartMs == 0 || now - _throttleWindowStartMs > 1000) {
      _throttleWindowBytes = 0;
      _throttleWindowStartMs = now;
    }
    _throttleWindowBytes += bytes;
    final bytesPerMs = _speedLimitKbps * 1024 / 1000;
    final targetMs = _throttleWindowBytes / bytesPerMs;
    final actualMs = (now - _throttleWindowStartMs).toDouble();
    final behindMs = targetMs - actualMs;
    if (behindMs < 1) return;
    final waitMs = behindMs > 1000 ? 1000 : behindMs;
    await Future<void>.delayed(Duration(milliseconds: waitMs.round()));
  }

  /// 测试缝：直接驱动一次节流，避免测试里造真实网络吞吐。
  @visibleForTesting
  Future<void> debugThrottleForTests(int bytes) => _throttle(bytes);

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
          'speedLimitKbps': _speedLimitKbps,
          'autoRetry': _autoRetry,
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
    _stopWifiWatch();
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    _saveTimer?.cancel();
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
    super.dispose();
  }

  /// 测试用：清空内存、临时目录与持久化状态。
  @visibleForTesting
  Future<void> resetForTests({
    Directory? directory,
    List<DownloadTask> tasks = const [],
  }) async {
    _stopWifiWatch();
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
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
    _speedLimitKbps = 0;
    _autoRetry = true;
    _throttleWindowBytes = 0;
    _throttleWindowStartMs = 0;
    _speedSamples.clear();
    _loaded = true;
    _loading = null;
    _prefs = null;
    _onlyWifi = false;
    _lastWifiOk = null;
    overrideDirectory = directory;
    // 允许只在内存里预置任务（配合真实文件），用于验证读盘统计而不走网络。
    _tasks.addAll(tasks);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      if (tasks.isEmpty) {
        await prefs.remove(_prefsKey);
      } else {
        await prefs.setString(
          _prefsKey,
          jsonEncode({
            'v': 2,
            'wifiOnly': _onlyWifi,
            'concurrency': _concurrency,
            'speedLimitKbps': _speedLimitKbps,
            'autoRetry': _autoRetry,
            'tasks': [for (final task in _tasks) task.toJson()],
          }),
        );
      }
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

/// 这个错误值不值得自动重试。
///
/// 可重试：连接类错误、超时、5xx、408（请求超时）、429（限流）。
/// 不可重试：4xx 其余状态码（地址错、无权限、404）、格式问题（加密方式
/// 不支持、播放列表结构不对、分片为空）——重试只会重复同样的失败。
bool _isRetryable(Object error) {
  if (error is FormatException) return false;
  if (error is SocketException || error is TimeoutException) return true;
  if (error is HttpException) {
    final http = RegExp(r'HTTP (\d{3})').firstMatch(error.message);
    final code = int.tryParse(http?.group(1) ?? '');
    if (code == null) return true;
    if (code == 408 || code == 429) return true;
    return code >= 500;
  }
  final text = '$error';
  if (text.contains('Connection closed') || text.contains('Connection reset')) {
    return true;
  }
  return true;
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
  _HlsSegment(this.uri, this.keyUri, this.iv, {this.rangeStart, this.rangeLength});
  final Uri uri;
  final String? keyUri;
  final Uint8List iv;

  /// `#EXT-X-BYTERANGE`：同一个文件里的字节区间。fMP4 常用。
  final int? rangeStart;
  final int? rangeLength;

  bool get hasRange => rangeLength != null && rangeLength! > 0;
}

/// `#EXT-X-MAP`：fMP4 的初始化段（moov），必须先写进成品文件开头，
/// 否则后续分片无法解码。
class _HlsInitSegment {
  _HlsInitSegment(this.uri, {this.rangeStart, this.rangeLength});
  final Uri uri;
  final int? rangeStart;
  final int? rangeLength;

  bool get hasRange => rangeLength != null && rangeLength! > 0;
}

class _ParsedMediaPlaylist {
  _ParsedMediaPlaylist(this.segments, {this.initSegment});
  final List<_HlsSegment> segments;
  final _HlsInitSegment? initSegment;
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
  _HlsInitSegment? initSegment;
  // EXT-X-BYTERANGE 只带长度时，起点接在上一段末尾（同一 URI 才有意义）。
  final rangeCursor = <String, int>{};
  int? pendingRangeStart;
  int? pendingRangeLength;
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
    if (line.startsWith('#EXT-X-MAP:')) {
      // fMP4 的初始化段：URI 必填，BYTERANGE 可选（"长度@起点" 或 "长度"）。
      final attrs = _parseAttributes(line.substring('#EXT-X-MAP:'.length));
      final uri = attrs['URI'];
      if (uri == null || uri.isEmpty) {
        throw const FormatException('fMP4 初始化段缺少地址');
      }
      int? start;
      int? length;
      final range = attrs['BYTERANGE'];
      if (range != null && range.isNotEmpty) {
        final at = range.indexOf('@');
        if (at < 0) {
          length = int.tryParse(range.trim());
          start = 0;
        } else {
          length = int.tryParse(range.substring(0, at).trim());
          start = int.tryParse(range.substring(at + 1).trim());
        }
      }
      initSegment = _HlsInitSegment(
        base.resolve(uri),
        rangeStart: start,
        rangeLength: length,
      );
      continue;
    }
    if (line.startsWith('#EXT-X-BYTERANGE:')) {
      final value = line.substring('#EXT-X-BYTERANGE:'.length).trim();
      final at = value.indexOf('@');
      if (at < 0) {
        pendingRangeLength = int.tryParse(value);
        pendingRangeStart = null;
      } else {
        pendingRangeLength = int.tryParse(value.substring(0, at).trim());
        pendingRangeStart = int.tryParse(value.substring(at + 1).trim());
      }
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
    final resolved = base.resolve(line);
    int? segStart;
    int? segLength;
    if (pendingRangeLength != null) {
      segLength = pendingRangeLength;
      segStart = pendingRangeStart ?? rangeCursor[resolved.toString()] ?? 0;
      rangeCursor[resolved.toString()] = segStart + segLength;
      pendingRangeLength = null;
      pendingRangeStart = null;
    }
    segments.add(
      _HlsSegment(
        resolved,
        currentKeyUri,
        currentExplicitIv ?? _sequenceIv(seq),
        rangeStart: segStart,
        rangeLength: segLength,
      ),
    );
  }
  return _ParsedMediaPlaylist(segments, initSegment: initSegment);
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
