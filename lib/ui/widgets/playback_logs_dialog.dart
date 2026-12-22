import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/theme.dart';
import '../../services/player/playback_log_store.dart';
import 'lcb_dialog_shell.dart' show LcbDialogShell;
import 'remote_dialog_scope.dart';

/// 设置 → 数据与存储 → 播放日志。列出本机留档，允许导出单份或全部 zip。
/// 每次播放单独一个文件，超 8MB 停写，最多 20 份 / 50MB，内容当场脱敏。
Future<void> showPlaybackLogsDialog(BuildContext context) {
  return showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => const _PlaybackLogsDialog(),
  );
}

class _PlaybackLogsDialog extends StatefulWidget {
  const _PlaybackLogsDialog();

  @override
  State<_PlaybackLogsDialog> createState() => _PlaybackLogsDialogState();
}

class _PlaybackLogsDialogState extends State<_PlaybackLogsDialog> {
  List<PlaybackLogFile> _files = const [];
  String? _message;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _files = PlaybackLogStore.list());

  Future<void> _exportOne(PlaybackLogFile file) async {
    final dir = Directory(p.join(PlaybackLogStore.directory().path, 'exports'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    final target = p.join(dir.path, file.name);
    try {
      await PlaybackLogStore.exportOne(file, targetPath: target);
      if (mounted) setState(() => _message = '日志已导出到 $target');
    } on Object {
      if (mounted) setState(() => _message = '没能导出日志');
    }
  }

  Future<void> _exportAll() async {
    final dir = Directory(p.join(PlaybackLogStore.directory().path, 'exports'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    final target = p.join(dir.path, 'playback-logs.zip');
    try {
      await PlaybackLogStore.exportAllZip(targetPath: target);
      if (mounted) setState(() => _message = '日志已导出到 $target');
    } on Object {
      if (mounted) setState(() => _message = '没能导出日志');
    }
  }

  @override
  Widget build(BuildContext context) {
    return LcbDialogShell(
      title: '播放日志',
      width: 620,
      bottomPadding: 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          Text(
            '每次播放单独存一个日志文件；最多保留 20 个、合计不超过 50 MB，'
            '每个不超过 8 MB。日志只记地址的主机和路径，不记账号、密钥等参数。',
            style: TextStyle(
              fontSize: LcbType.caption,
              color: LcbColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 280,
            child: _files.isEmpty
                ? Center(
                    child: Text(
                      '还没有播放日志',
                      style: TextStyle(color: LcbColors.textSecondary),
                    ),
                  )
                : ListView.builder(
                    itemCount: _files.length,
                    itemBuilder: (_, i) {
                      final f = _files[i];
                      return ListTile(
                        dense: true,
                        leading: const Icon(CupertinoIcons.doc_text),
                        title: Text(
                          f.name,
                          style: const TextStyle(fontSize: LcbType.bodyLarge),
                        ),
                        subtitle: Text(
                          '${f.createdAt.toString().substring(0, 19)} · ${f.bytes ~/ 1024} KB',
                          style: const TextStyle(fontSize: LcbType.labelSmall),
                        ),
                        trailing: TextButton(
                          onPressed: () => _exportOne(f),
                          child: const Text('导出'),
                        ),
                      );
                    },
                  ),
          ),
          if (_message != null) ...[
            const SizedBox(height: 8),
            Text(
              _message!,
              style: TextStyle(
                fontSize: LcbType.caption,
                color: LcbColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _exportAll,
                child: const Text('导出全部日志（zip）'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('关闭'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
