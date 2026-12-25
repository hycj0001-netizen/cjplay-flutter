import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../services/download_manager.dart';

/// 安卓原版风格「缓存」页：仅 WiFi 下载开关、空态提示、真实下载任务队列。
/// 缓存文件的下载/暂停/续传/删除由 [DownloadManager] 负责；已完成的条目可通过
/// [onPlayTask] 交给壳层用本地文件播放。
class ArcaneCachePage extends StatefulWidget {
  const ArcaneCachePage({super.key, this.onPlayTask, this.showTitle = true});

  final void Function(DownloadTask task)? onPlayTask;
  final bool showTitle;

  @override
  State<ArcaneCachePage> createState() => _ArcaneCachePageState();
}

/// 缓存任务的排序方式。三种都只用任务自身的真实字段，不猜。
enum _CacheSort {
  recent('最近加入'),
  largest('体积最大'),
  status('按状态');

  const _CacheSort(this.label);
  final String label;
}

class _ArcaneCachePageState extends State<ArcaneCachePage> {
  final DownloadManager _manager = DownloadManager.instance;
  ({int files, int bytes}) _stats = (files: 0, bytes: 0);
  bool _statsLoading = true;

  /// 任务列表筛选：null = 全部；否则只看该状态。
  DownloadStatus? _filter;

  /// 任务排序方式。默认「最近加入」——刚点的下载就在最上面。
  _CacheSort _sort = _CacheSort.recent;
  static const _sortPrefsKey = 'flutter.arcaneCacheSort';

  Future<void> _loadSortPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sortPrefsKey);
      if (raw == null || !mounted) return;
      final found = _CacheSort.values.where((s) => s.name == raw);
      if (found.isEmpty) return;
      setState(() => _sort = found.first);
    } on Object {
      // 偏好不可用时保持默认排序。
    }
  }

  /// 排序比较器：三种方式都以「时间」做最终打破平局，列表顺序才稳定。
  int _compareTasks(DownloadTask a, DownloadTask b) {
    switch (_sort) {
      case _CacheSort.recent:
        return b.createdAt.compareTo(a.createdAt);
      case _CacheSort.largest:
        // 总长未知（HLS 按分片记、直链还没拿到 contentLength）时退回已下载量。
        final bySize = _sizeOf(b).compareTo(_sizeOf(a));
        return bySize != 0 ? bySize : b.createdAt.compareTo(a.createdAt);
      case _CacheSort.status:
        final byStatus = _statusRank(a).compareTo(_statusRank(b));
        return byStatus != 0 ? byStatus : b.createdAt.compareTo(a.createdAt);
    }
  }

  static int _sizeOf(DownloadTask task) =>
      task.totalBytes > 0 ? task.totalBytes : task.receivedBytes;

  /// 进行中 → 排队 → 失败 → 已完成 → 已暂停：需要处理的排前面。
  static int _statusRank(DownloadTask task) => switch (task.status) {
        DownloadStatus.downloading => 0,
        DownloadStatus.queued => 1,
        DownloadStatus.failed => 2,
        DownloadStatus.completed => 3,
        DownloadStatus.paused => 4,
      };

  Future<void> _setSort(_CacheSort next) async {
    if (_sort == next) return;
    setState(() => _sort = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sortPrefsKey, next.name);
    } on Object {
      // 写不进去也不回滚：本次会话按新排序显示。
    }
  }

  /// 「全部暂停 / 全部继续」这种批量小按钮的统一尺寸：比主按钮小一圈，
  /// 允许在窄屏换行，不撑高工具栏。
  static final ButtonStyle _batchStyle = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    minimumSize: const Size(0, 32),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onChanged);
    unawaited(_manager.ensureLoaded());
    unawaited(_refreshStats());
    unawaited(_loadSortPrefs());
  }

  @override
  void dispose() {
    _manager.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    unawaited(_refreshStats());
  }

  /// 已完成缓存的占用每次都从磁盘真实文件重新读，避免显示过期数字。
  Future<void> _refreshStats() async {
    final stats = await _manager.completedStats();
    if (!mounted) return;
    if (stats.files == _stats.files && stats.bytes == _stats.bytes) {
      if (_statsLoading) setState(() => _statsLoading = false);
      return;
    }
    setState(() {
      _stats = stats;
      _statsLoading = false;
    });
  }

  Future<void> _confirmRemove(DownloadTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除缓存'),
        content: Text('删除「${task.title} ${task.episode}」？已下载的文件也会一起移除。'),
        actions: [
          TextButton(
            key: const ValueKey('arcane-cache-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey('arcane-cache-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _manager.remove(task.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = LcbColors.isDark;
    final ink = dark ? const Color(0xFFF1F5FB) : const Color(0xFF1F2937);
    final quiet = dark ? const Color(0xFF9AA7BA) : const Color(0xFF7C8798);
    final allTasks = [..._manager.tasks]..sort(_compareTasks);
    final tasks = _filter == null
        ? allTasks
        : [
            for (final task in allTasks)
              if (task.status == _filter) task,
          ];
    final activeCount = allTasks
        .where(
          (task) =>
              task.status == DownloadStatus.downloading ||
              task.status == DownloadStatus.queued,
        )
        .length;
    final doneCount = allTasks
        .where((task) => task.status == DownloadStatus.completed)
        .length;
    final failedCount = allTasks
        .where((task) => task.status == DownloadStatus.failed)
        .length;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF111720), Color(0xFF0C1017)]
              : const [Color(0xFFF8FAFF), Color(0xFFECF2FA)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -70,
            top: -80,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark
                    ? const Color(0x0FFFFFFF)
                    : const Color(0x99FFFFFF),
              ),
            ),
          ),
          ListView(
            key: const ValueKey('arcane-cache-list'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            children: [
              Row(
                children: [
                  if (widget.showTitle)
                    Text(
                      '缓存',
                      key: const ValueKey('arcane-cache-title'),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  const Spacer(),
                  Text(
                    '仅 WiFi 下载',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: quiet,
                    ),
                  ),
                  const SizedBox(width: 6),
                  CupertinoSwitch(
                    key: const ValueKey('arcane-cache-wifi-switch'),
                    value: _manager.onlyWifi,
                    activeTrackColor: dark
                        ? const Color(0xFF6E92C4)
                        : const Color(0xFF3E5F8C),
                    onChanged: (value) =>
                        unawaited(_manager.setOnlyWifi(value)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '同时下载',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: quiet,
                    ),
                  ),
                  for (final n in const [1, 2, 3])
                    InkWell(
                      key: ValueKey('arcane-cache-concurrency-$n'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => unawaited(_manager.setConcurrency(n)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _manager.concurrency == n
                              ? (dark
                                    ? const Color(0x33FFFFFF)
                                    : const Color(0xFFE4EAF3))
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _manager.concurrency == n
                                ? (dark
                                      ? const Color(0x66FFFFFF)
                                      : const Color(0xFF3E5F8C))
                                : (dark
                                      ? const Color(0x22FFFFFF)
                                      : const Color(0xFFDCE4EF)),
                          ),
                        ),
                        child: Text(
                          '$n 项',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _manager.concurrency == n
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                  TextButton.icon(
                    key: const ValueKey('arcane-cache-clear-completed'),
                    onPressed: allTasks.any(
                      (task) => task.status == DownloadStatus.completed,
                    )
                        ? () => unawaited(_manager.clearCompleted())
                        : null,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                    label: const Text('清理已完成'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                key: const ValueKey('arcane-cache-stats'),
                children: [
                  Icon(
                    CupertinoIcons.folder,
                    size: 15,
                    color: quiet,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _statsLoading
                        ? '正在统计缓存占用…'
                        : (_stats.files == 0
                              ? '还没有已完成的缓存文件'
                              : '已缓存 ${_stats.files} 个文件 · 占用 ${_formatBytes(_stats.bytes)}'),
                    key: const ValueKey('arcane-cache-stats-text'),
                    style: TextStyle(fontSize: 12.5, color: quiet),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final entry in <(String, DownloadStatus?, int)>[
                    ('全部', null, allTasks.length),
                    ('下载中', DownloadStatus.downloading, activeCount),
                    ('已完成', DownloadStatus.completed, doneCount),
                    ('失败', DownloadStatus.failed, failedCount),
                  ])
                    InkWell(
                      key: ValueKey('arcane-cache-filter-${entry.$1}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _filter = entry.$2),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _filter == entry.$2
                              ? (dark
                                    ? const Color(0x33FFFFFF)
                                    : const Color(0xFFE4EAF3))
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _filter == entry.$2
                                ? (dark
                                      ? const Color(0x66FFFFFF)
                                      : const Color(0xFF3E5F8C))
                                : (dark
                                      ? const Color(0x22FFFFFF)
                                      : const Color(0xFFDCE4EF)),
                          ),
                        ),
                        child: Text(
                          '${entry.$1} ${entry.$3}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _filter == entry.$2
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              // 排序是本地偏好（flutter.arcaneCacheSort），重开页面仍按上次的选择。
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '排序',
                    style: TextStyle(fontSize: 12, color: quiet),
                  ),
                  for (final mode in _CacheSort.values)
                    InkWell(
                      key: ValueKey('arcane-cache-sort-${mode.name}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => unawaited(_setSort(mode)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _sort == mode
                              ? (dark
                                    ? const Color(0x33FFFFFF)
                                    : const Color(0xFFE4EAF3))
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _sort == mode
                                ? (dark
                                      ? const Color(0x66FFFFFF)
                                      : const Color(0xFF3E5F8C))
                                : (dark
                                      ? const Color(0x22FFFFFF)
                                      : const Color(0xFFDCE4EF)),
                          ),
                        ),
                        child: Text(
                          mode.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _sort == mode
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    key: const ValueKey('arcane-cache-pause-all'),
                    onPressed: allTasks.any(
                      (task) =>
                          task.status == DownloadStatus.downloading ||
                          task.status == DownloadStatus.queued,
                    )
                        ? () => unawaited(_manager.pauseAll())
                        : null,
                    icon: const Icon(Icons.pause_circle_outline, size: 17),
                    label: const Text('全部暂停'),
                    style: _batchStyle,
                  ),
                  TextButton.icon(
                    key: const ValueKey('arcane-cache-resume-all'),
                    onPressed: allTasks.any(
                      (task) =>
                          task.status == DownloadStatus.paused ||
                          task.status == DownloadStatus.failed,
                    )
                        ? () => unawaited(_manager.resumeAll())
                        : null,
                    icon: const Icon(Icons.play_circle_outline, size: 17),
                    label: const Text('全部继续'),
                    style: _batchStyle,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (tasks.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 96),
                  child: Column(
                    children: [
                      Container(
                        width: 92,
                        height: 92,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dark
                              ? const Color(0x1FFFFFFF)
                              : const Color(0xCCFFFFFF),
                        ),
                        child: Icon(
                          CupertinoIcons.tray_arrow_down,
                          size: 38,
                          color: quiet,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        _filter == null ? '还没有缓存的剧集' : '这个状态下没有任务',
                        key: const ValueKey('arcane-cache-empty-title'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _filter == null
                            ? '在详情页选择剧集并点下载，缓存完成后可离线观看'
                            : '切换上面的“全部”可以看其它缓存任务',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13.5, color: quiet),
                      ),
                    ],
                  ),
                )
              else
                for (final task in tasks) _buildTask(task, dark, ink, quiet),
            ],
          ),
        ],
      ),
    );
  }

  /// 剩余时间写成中文：不足 1 分写秒，不足 1 小时写分秒，再长写时分。
  static String _formatEta(int seconds) {
    if (seconds <= 0) return '即将完成';
    if (seconds < 60) return '$seconds 秒';
    if (seconds < 3600) {
      final m = seconds ~/ 60;
      final s = seconds % 60;
      return s == 0 ? '$m 分' : '$m 分 $s 秒';
    }
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    return m == 0 ? '$h 小时' : '$h 小时 $m 分';
  }

  Widget _buildTask(
    DownloadTask task,
    bool dark,
    Color ink,
    Color quiet,
  ) {
    // 自动重试期间任务仍是 queued，但状态是「等退避」而不是普通排队：
    // 两者对用户意义不同，文案必须分开，否则会被当成卡住。
    final waitingRetry =
        task.status == DownloadStatus.queued && task.retryCount > 0;
    final statusText = switch (task.status) {
      DownloadStatus.queued => waitingRetry
          ? '等待重试 ${task.retryCount}/${DownloadManager.maxAutoRetries}'
          : '排队中',
      DownloadStatus.downloading => '下载中',
      DownloadStatus.paused => '已暂停',
      DownloadStatus.completed => '已完成',
      DownloadStatus.failed => '下载失败',
    };
    final progress = task.progress;
    final progressLabel = task.isHls && task.segmentsTotal > 0
        ? '已缓存 ${task.segmentsDone}/${task.segmentsTotal} 段'
        : (task.totalBytes > 0
              ? '${_formatBytes(task.receivedBytes)} / ${_formatBytes(task.totalBytes)}'
              : (task.receivedBytes > 0
                    ? _formatBytes(task.receivedBytes)
                    : ''));
    // 速度与剩余时间都来自管理器的实测样本，样本不够时这两段不显示，
    // 不用估算值糊弄。
    final speed = task.status == DownloadStatus.downloading
        ? _manager.speedOf(task.id)
        : null;
    final eta = task.status == DownloadStatus.downloading
        ? _manager.etaSecondsOf(task.id)
        : null;
    final speedLabel = speed == null
        ? ''
        : (task.isHls
              ? '$speed 段/秒'
              : '${_formatBytes(speed)}/s');
    final etaLabel = eta == null ? '' : _formatEta(eta);
    final canResume =
        task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed;
    final canPause =
        task.status == DownloadStatus.downloading ||
        task.status == DownloadStatus.queued;
    final error = task.error;
    return Container(
      key: ValueKey('arcane-cache-task-${task.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: dark ? const Color(0x24FFFFFF) : const Color(0xD9FFFFFF),
        border: Border.all(
          color: dark ? const Color(0x22FFFFFF) : const Color(0xCCFFFFFF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0x33FFFFFF)
                      : const Color(0xFFE9EEF6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  task.episode.isEmpty ? '正片' : task.episode,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: quiet,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                statusText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: waitingRetry
                      ? (dark
                            ? const Color(0xFFE8C27A)
                            : const Color(0xFF9A6B12))
                      : (task.status == DownloadStatus.failed
                            ? const Color(0xFFD9534F)
                            : (task.status == DownloadStatus.completed
                                  ? (dark
                                        ? const Color(0xFF8FC7A2)
                                        : const Color(0xFF3C7A4F))
                                  : quiet)),
                ),
              ),
              if (progress != null && task.status == DownloadStatus.downloading)
                Text(
                  '  ${(progress * 100).round()}%',
                  style: TextStyle(fontSize: 12, color: quiet),
                ),
              const Spacer(),
              if (progressLabel.isNotEmpty)
                Text(
                  progressLabel,
                  style: TextStyle(fontSize: 12, color: quiet),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: task.status == DownloadStatus.completed
                  ? 1.0
                  : (progress ?? 0).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: dark
                  ? const Color(0x33FFFFFF)
                  : const Color(0xFFE4EAF3),
              valueColor: AlwaysStoppedAnimation<Color>(
                task.status == DownloadStatus.failed
                    ? const Color(0xFFD9534F)
                    : (dark
                          ? const Color(0xFFA9C6EE)
                          : const Color(0xFF3E5F8C)),
              ),
            ),
          ),
          if (speedLabel.isNotEmpty || etaLabel.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              key: ValueKey('arcane-cache-speed-${task.id}'),
              children: [
                if (speedLabel.isNotEmpty)
                  Text(
                    speedLabel,
                    style: TextStyle(fontSize: 11.5, color: quiet),
                  ),
                if (speedLabel.isNotEmpty && etaLabel.isNotEmpty)
                  Text(
                    ' · ',
                    style: TextStyle(fontSize: 11.5, color: quiet),
                  ),
                if (etaLabel.isNotEmpty)
                  Text(
                    '剩余 $etaLabel',
                    style: TextStyle(fontSize: 11.5, color: quiet),
                  ),
              ],
            ),
          ],
          if (error != null && error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: const TextStyle(fontSize: 12, color: Color(0xFFD9534F)),
            ),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (canPause)
                TextButton.icon(
                  key: ValueKey('arcane-cache-pause-${task.id}'),
                  onPressed: () => unawaited(_manager.pause(task.id)),
                  icon: const Icon(Icons.pause, size: 18),
                  label: const Text('暂停'),
                ),
              if (canResume)
                TextButton.icon(
                  key: ValueKey('arcane-cache-resume-${task.id}'),
                  onPressed: () => unawaited(_manager.resume(task.id)),
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: Text(
                    task.status == DownloadStatus.failed ? '重试' : '继续',
                  ),
                ),
              if (task.status == DownloadStatus.completed &&
                  widget.onPlayTask != null)
                TextButton.icon(
                  key: ValueKey('arcane-cache-play-${task.id}'),
                  onPressed: () => widget.onPlayTask!(task),
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: const Text('播放'),
                ),
              IconButton(
                key: ValueKey('arcane-cache-remove-${task.id}'),
                tooltip: '删除',
                onPressed: () => unawaited(_confirmRemove(task)),
                icon: Icon(Icons.delete_outline, size: 20, color: quiet),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
