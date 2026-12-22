/// AI 集名/标题整理：只走用户自己填的 OpenAI 兼容接口。
/// 没配置或 AI 出错时退回 [TitleCleaner] 的本地规则（对齐 1.1.9 明文）。
library;

import 'dart:convert';
import 'dart:io';

import 'title_cleaner.dart';

class AiTitleConfig {
  const AiTitleConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
  });

  final String baseUrl;
  final String model;
  final String apiKey;

  bool get ready => apiKey.trim().isNotEmpty && baseUrl.trim().isNotEmpty;
}

/// 批量整理结果：[items] 与输入顺序一致；[usedFallback] 表示 AI 不可用、
/// 已用本地规则兜底（设置页据此提示用户）。
class AiCleanResult {
  const AiCleanResult({
    required this.items,
    required this.usedFallback,
  });

  final List<String> items;
  final bool usedFallback;
}

class AiTitleCleaner {
  AiTitleCleaner._();

  static const maxPerRequest = 40;

  /// 整理集名列表。sort 里要做搜索，限制每批数量。
  static Future<AiCleanResult> cleanEpisodes(
    List<String> raw,
    AiTitleConfig config, {
    bool onlyEpisodeNumber = false,
  }) async {
    if (raw.isEmpty) return const AiCleanResult(items: [], usedFallback: false);
    final fallback = <String>[
      for (var i = 0; i < raw.length; i++)
        TitleCleaner.cleanEpisode(raw[i], index: i, onlyEpisodeNumber: onlyEpisodeNumber),
    ];
    if (!config.ready) {
      return AiCleanResult(items: fallback, usedFallback: true);
    }
    try {
      final cleaned = <String>[];
      for (var start = 0; start < raw.length; start += maxPerRequest) {
        final end = (start + maxPerRequest).clamp(0, raw.length);
        cleaned.addAll(await _batchEpisodes(raw.sublist(start, end), config, onlyEpisodeNumber));
      }
      return AiCleanResult(items: cleaned, usedFallback: false);
    } on Object {
      // AI 出错一律退回本地规则，不影响播放。
      return AiCleanResult(items: fallback, usedFallback: true);
    }
  }

  /// 整理标题/搜索结果。返回与输入等长的洁净标题。
  static Future<AiCleanResult> cleanTitles(
    List<String> raw,
    AiTitleConfig config,
  ) async {
    if (raw.isEmpty) return const AiCleanResult(items: [], usedFallback: false);
    final fallback = [for (final t in raw) TitleCleaner.cleanTitle(t)];
    if (!config.ready) {
      return AiCleanResult(items: fallback, usedFallback: true);
    }
    try {
      final cleaned = <String>[];
      for (var start = 0; start < raw.length; start += maxPerRequest) {
        final end = (start + maxPerRequest).clamp(0, raw.length);
        cleaned.addAll(await _batchTitles(raw.sublist(start, end), config));
      }
      return AiCleanResult(items: cleaned, usedFallback: false);
    } on Object {
      return AiCleanResult(items: fallback, usedFallback: true);
    }
  }

  static Future<List<String>> _batchEpisodes(
    List<String> lines,
    AiTitleConfig config,
    bool onlyEpisodeNumber,
  ) async {
    final hint = onlyEpisodeNumber
        ? 'Output only the episode number as 第N集.'
        : 'Output a clean episode label. Keep season/episode codes like S01E03 '
            'when present, otherwise 第N集.';
    return _ask(
      system: 'You clean messy Chinese video episode titles. '
          'Remove inserted symbols, bluray/quality tags, keep the real episode '
          'number. $hint One result per line, same order, no numbering.',
      lines: lines,
      config: config,
    );
  }

  static Future<List<String>> _batchTitles(
    List<String> lines,
    AiTitleConfig config,
  ) async {
    return _ask(
      system: 'You clean messy Chinese video titles. Remove inserted symbols '
          'used to evade censorship, quality/codec tags (1080P, WEB-DL, HDR), '
          'but keep the real movie/show name. Output one cleaned title per line, '
          'same order, no numbering, no season/episode code.',
      lines: lines,
      config: config,
    );
  }

  static Future<List<String>> _ask({
    required String system,
    required List<String> lines,
    required AiTitleConfig config,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    final uri = Uri.parse(
      '${config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '')}/chat/completions',
    );
    final body = jsonEncode({
      'model': config.model.trim().isEmpty ? 'gpt-4o-mini' : config.model.trim(),
      'temperature': 0.2,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': lines.join('\n')},
      ],
    });
    try {
      final request = await client.postUrl(uri);
      request.headers
        ..set('content-type', 'application/json')
        ..set('authorization', 'Bearer ${config.apiKey.trim()}');
      final bytes = utf8.encode(body);
      request.headers.set('content-length', bytes.length);
      request.add(bytes);
      final response = await request.close().timeout(const Duration(seconds: 30));
      final raw = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException('AI 整理失败，HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(raw);
      final choices = decoded is Map ? decoded['choices'] : null;
      final first = choices is List && choices.isNotEmpty ? choices[0] : null;
      final message = first is Map ? first['message'] : null;
      final content = message is Map ? message['content'] : null;
      if (content is! String) throw const FormatException('AI 没有给出整理结果');
      final result = content
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (result.length != lines.length) {
        throw const FormatException('AI 整理返回的行数不对，已经丢弃这一批');
      }
      return result;
    } finally {
      client.close();
    }
  }
}
