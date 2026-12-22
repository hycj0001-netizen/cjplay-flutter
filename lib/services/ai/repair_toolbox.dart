import 'dart:convert';
import 'dart:io';

import 'ai_repair.dart';

/// 现场运行源的工具口。生产接线用 ScriptSources 拿到的 TvBoxSource.host.call，
/// 测试给假实现；返回给模型的文本要忠实于真实结果。
typedef AiRepairSpiderCall =
    Future<String> Function(String method, Map<String, dynamic> args);

/// HTTP 请求 seam。生产走真实 HttpClient；测试给假实现，不发网络请求。
typedef AiRepairHttpRequest = Future<String> Function(
  Uri uri,
  String method,
  Map<String, String> headers,
  String body,
);

/// 1.1.9 的六个工具里真正干活的五个（finish 由会话处理）。
///
/// 代码只在内存副本上改；[applyToSource] 才会写回，且写回前先留备份。
/// 这样模型改坏了也只是一份副本，用户可以恢复。
class RepairToolbox implements AiRepairToolbox {
  RepairToolbox({
    required this.filePath,
    required String code,
    this.spiderCall,
    this.httpRequest,
  })  : _original = code,
        _working = code;

  final String filePath;
  final String _original;
  String _working;
  final AiRepairSpiderCall? spiderCall;
  final AiRepairHttpRequest? httpRequest;

  @override
  String get code => _working;

  @override
  bool get changed => _working != _original;

  @override
  void restore() => _working = _original;

  /// 确认后写回：先备份原代码，再写副本。返回备份文件路径。
  Future<File> applyToSource({required String backupPath}) async {
    final backup = File(backupPath);
    await backup.parent.create(recursive: true);
    await backup.writeAsString(_original, flush: true);
    final file = File(filePath);
    await file.writeAsString(_working, flush: true);
    return backup;
  }

  static const _maxResult = 8000;

  @override
  Future<String> call(String name, Map<String, dynamic> args) async {
    switch (name) {
      case 'read_source':
        return _read(args);
      case 'search_source':
        return _search(args);
      case 'edit_source':
        return _edit(args);
      case 'http_request':
        return await _http(args);
      case 'call_spider':
        return await _spider(args);
      default:
        return '未知工具：$name';
    }
  }

  String _read(Map<String, dynamic> args) {
    final lines = const LineSplitter().convert(_working);
    final start = (args['start'] is num ? (args['start'] as num).toInt() : 1);
    final count = (args['count'] is num ? (args['count'] as num).toInt() : 200);
    final from = start < 1 ? 0 : start - 1;
    final take = count < 1 || count > 400 ? 400 : count;
    final slice = lines.skip(from).take(take).toList();
    final body = [
      for (var i = 0; i < slice.length; i++)
        '${from + i + 1}: ${slice[i]}',
    ].join('\n');
    final tail = from + take < lines.length
        ? '\n（共 ${lines.length} 行，后面还有 ${lines.length - from - take} 行）'
        : '';
    return body.isEmpty ? '源码是空的' : '$body$tail';
  }

  String _search(Map<String, dynamic> args) {
    final pattern = '${args['pattern'] ?? ''}';
    if (pattern.isEmpty) return '搜索词不能为空';
    final regex = args['regex'] == true;
    Object matcher;
    try {
      matcher = regex ? RegExp(pattern) : pattern;
    } on Object catch (error) {
      return '搜索表达式无效：$error';
    }
    final lines = const LineSplitter().convert(_working);
    final hits = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final matched = matcher is RegExp
          ? matcher.hasMatch(lines[i])
          : lines[i].contains(matcher as String);
      if (!matched) continue;
      hits.add('${i + 1}: ${lines[i]}');
      if (hits.length >= 60) break;
    }
    if (hits.isEmpty) return '没有找到：$pattern';
    return '${hits.length} 处命中：\n${hits.join('\n')}';
  }

  String _edit(Map<String, dynamic> args) {
    final oldText = '${args['old_text'] ?? ''}';
    final newText = '${args['new_text'] ?? ''}';
    if (oldText.isEmpty) return 'old_text 不能为空';
    final first = _working.indexOf(oldText);
    if (first < 0) return 'old_text 在源码里找不到，修改没有生效';
    if (_working.indexOf(oldText, first + 1) >= 0) {
      return 'old_text 在源码里出现了多次，不能安全替换；请带上更多上下文';
    }
    _working = _working.replaceFirst(oldText, newText);
    return '已修改副本（${newText.length - oldText.length >= 0 ? '+' : ''}${newText.length - oldText.length} 字符）';
  }

  Future<String> _http(Map<String, dynamic> args) async {
    final rawUrl = '${args['url'] ?? ''}';
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme) return '网址无效：$rawUrl';
    final method = ('${args['method'] ?? 'GET'}').toUpperCase() == 'POST'
        ? 'POST'
        : 'GET';
    final headers = <String, String>{};
    final rawHeaders = args['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) => headers['$key'] = '$value');
    }
    final body = args['body'] == null ? '' : '${args['body']}';
    try {
      final raw = await (httpRequest ?? _defaultHttpRequest)(
        uri,
        method,
        headers,
        body,
      );
      return _clip(raw);
    } on Object catch (error) {
      return '请求失败：$error';
    }
  }

  /// 真请求：用 openUrl 才能支持 POST；超时明确，不无限等。
  static Future<String> _defaultHttpRequest(
    Uri uri,
    String method,
    Map<String, String> headers,
    String body,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.openUrl(method, uri);
      headers.forEach((key, value) => request.headers.set(key, value));
      if (body.isNotEmpty) request.add(utf8.encode(body));
      final response = await request.close().timeout(const Duration(seconds: 20));
      final raw = await response.transform(utf8.decoder).join();
      return 'HTTP ${response.statusCode}\n$raw';
    } finally {
      client.close();
    }
  }

  Future<String> _spider(Map<String, dynamic> args) async {
    final runner = spiderCall;
    if (runner == null) return '当前环境无法现场运行这个源（运行时没有装配）';
    final method = '${args['method'] ?? ''}';
    try {
      return _clip(await runner(method, args));
    } on Object catch (error) {
      return '运行 $method 失败：$error';
    }
  }

  static String _clip(String text, {int limit = _maxResult}) {
    if (text.length <= limit) return text;
    return '${text.substring(0, limit)}\n（结果过长，已截断 ${text.length - limit} 字符）';
  }
}
