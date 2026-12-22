import 'dart:convert';
import 'dart:io';

import 'ai_repair.dart';

/// AI 播放诊断：把这一场播放的真实状态和日志交给用户自己配的大模型，
/// 让它按 1.1.9 明文的判断框架给出「结论 + 建议」。
///
/// 1.1.9 app.so 的 system prompt 明确要求：看日志判断是否正常、定位是哪一环、
/// 给出现在就能试的办法，日志没体现用户说的问题就直接说明，不要编造。
/// 我们只有 mpv 一个内核，所以 prompt 里的「换 ExoPlayer / IJK」改成
/// 「切硬解 / 软解、换线路」等本机真正能做的动作。
///
/// 日志只保留本次播放内存里的 tick 与错误，发请求前统一脱敏：
/// 地址只留 scheme/host/path，请求头只留键名，不把 token 交给大模型。

/// 本次播放的滚动日志。原版每次播放单独落一个文件；这里不落盘，
/// 只留内存，避免为了诊断给应用增加日志文件管理负担。
class PlaybackLogBuffer {
  PlaybackLogBuffer({this.maxLines = 240});

  final int maxLines;
  final List<String> _lines = [];

  List<String> get lines => List<String>.unmodifiable(_lines);
  String get text => _lines.join('\n');

  void add(String line) {
    final flat = line.replaceAll('\n', ' ').trim();
    if (flat.isEmpty) return;
    _lines.add(flat);
    if (_lines.length > maxLines) {
      _lines.removeRange(0, _lines.length - maxLines);
    }
  }

  void clear() => _lines.clear();
}

/// 诊断所需的现场信息，全部来自播放器真实状态，没有就留空。
class PlaybackDiagnoseContext {
  const PlaybackDiagnoseContext({
    required this.title,
    required this.url,
    required this.platform,
    required this.kernel,
    required this.decoderMode,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.bufferSeconds,
    required this.buffering,
    this.quality,
    this.videoSize,
    this.fps,
    this.error,
    this.headerNames = const [],
    this.log = '',
  });

  final String title;
  final String url;
  final String platform;
  final String kernel;
  final String decoderMode;
  final int positionSeconds;
  final int durationSeconds;
  final int bufferSeconds;
  final bool buffering;
  final String? quality;
  final String? videoSize;
  final String? fps;
  final String? error;
  final List<String> headerNames;
  final String log;

  /// 地址脱敏：只留主机和路径，query（可能是 token / 签名）一律丢掉。
  static String sanitizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return '<非网络地址>';
    return '${uri.scheme}://${uri.host}${uri.path}';
  }

  /// 日志里出现的地址同样脱敏，避免错误文本把签名带进请求。
  static String sanitizeLog(String text) =>
      text.replaceAllMapped(RegExp(r'https?://[^\s<>，。；]+'), (match) {
        return sanitizeUrl(match.group(0) ?? '');
      });

  Map<String, dynamic> toPayload() => <String, dynamic>{
        '片名': title,
        '地址': sanitizeUrl(url),
        '平台': platform,
        '内核': kernel,
        '解码': decoderMode,
        '进度秒': positionSeconds,
        '总时长秒': durationSeconds,
        '已缓冲秒': bufferSeconds,
        '缓冲中': buffering,
        '清晰度': quality ?? '',
        '画面尺寸': videoSize ?? '',
        '帧率': fps ?? '',
        '播放器错误': error ?? '',
        '请求头名称': headerNames,
      };
}

class PlaybackDiagnoseResult {
  const PlaybackDiagnoseResult({
    this.markdown = '',
    this.error,
    this.payload = '',
  });

  final String markdown;
  final String? error;
  final String payload;

  bool get ok => error == null;
}

/// chat seam：返回这次回答的正文。测试注入假实现，不需要 Key 或网络。
typedef PlaybackDiagnoseChat = Future<String> Function(
  String system,
  String user,
);

class PlaybackDiagnoseSession {
  PlaybackDiagnoseSession({
    required this.config,
    PlaybackDiagnoseChat? chat,
  }) : _chat = chat ?? ((system, user) => _defaultHttpChat(config, system, user));

  final AiRepairConfig config;
  final PlaybackDiagnoseChat _chat;

  static const systemPrompt = '''
你是视频播放器 App「来催吧」的播放诊断助手。App 在 Windows 和 Android 上用 MPV（libmpv）作为唯一播放内核，可硬解（auto-safe）或软解；网络片源有时经过本机中转。
用户会给你：当前播放的基本信息、这次播放的内核状态日志（含每 5 秒一行的 tick：进度、已缓冲、缓冲余量 ahead、是否在缓冲、画面尺寸、帧率；以及播放器错误行），以及他遇到的问题。

请根据日志判断：
1. 播放本身是否正常（有没有真正出错、缓冲是否够、有没有持续丢帧、解码是否退回了软解、音频输出是否异常等）；
2. 问题最可能出在哪一环：片源 / 服务器（HTTP 错误、下载慢、地址失效）、网络、解码（设备解码器不支持、HDR / 杜比视界、10 位 HEVC、VVC）、内核设置（缓冲太小、自定义 mpv.conf）、App 本身，还是设备性能；
3. 用户现在就能试的办法（例如切硬解 / 软解、换线路、重新打开这一集、调整缓冲），按最可能有效的排前面。
我们是单内核播放器，不要建议切换到其他播放内核。
日志没有体现用户说的问题时直接说明，不要编造。看不出的就说看不出、需要什么信息。

用简体中文、Markdown 回答，简洁，结构：**结论**（一两句）

**建议**（编号列表）
''';

  /// 1.1.9 明文里的请求抬头，改成我们的应用名。
  static String buildUserMessage(String problem, PlaybackDiagnoseContext ctx) {
    final described = problem.trim();
    final question = described.isEmpty ? '（用户没有描述问题，请根据日志判断）' : described;
    final logs = PlaybackDiagnoseContext.sanitizeLog(ctx.log);
    final trimmedLogs = logs.length > 12000 ? logs.substring(logs.length - 12000) : logs;
    return '【来催吧 播放诊断】\n'
        '问题：\n$question\n\n'
        '播放信息：\n${jsonEncode(ctx.toPayload())}\n\n'
        '本次日志：\n${trimmedLogs.isEmpty ? '（这次播放还没有记录到日志）' : trimmedLogs}';
  }

  Future<PlaybackDiagnoseResult> run({
    required String problem,
    required PlaybackDiagnoseContext context,
  }) async {
    if (!config.ready) {
      return const PlaybackDiagnoseResult(
        error: '还没有配置大模型：到 设置 → AI 大模型 填好服务商、API Key 和模型后再来。',
      );
    }
    final user = buildUserMessage(problem, context);
    try {
      final answer = (await _chat(systemPrompt, user)).trim();
      if (answer.isEmpty) {
        return PlaybackDiagnoseResult(payload: user, error: '大模型没有给出诊断内容');
      }
      return PlaybackDiagnoseResult(markdown: answer, payload: user);
    } on Object catch (error) {
      return PlaybackDiagnoseResult(payload: user, error: '诊断失败：$error');
    }
  }

  static Future<String> _defaultHttpChat(
    AiRepairConfig config,
    String system,
    String user,
  ) async {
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
        {'role': 'user', 'content': user},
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
      final response = await request.close().timeout(const Duration(seconds: 120));
      final raw = await response.transform(utf8.decoder).join();
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const FormatException('AI API Key 无效或没有权限');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException('大模型请求失败，HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(raw);
      final choices = decoded is Map ? decoded['choices'] : null;
      final first = choices is List && choices.isNotEmpty ? choices[0] : null;
      final message = first is Map ? first['message'] : null;
      final content = message is Map ? message['content'] : null;
      if (content is! String) throw const FormatException('大模型返回格式不对');
      return content;
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('连不上大模型接口，检查地址和网络：$error');
    } finally {
      client.close();
    }
  }
}

/// 当前平台的真实名字，不猜。
String playbackDiagnosePlatform() {
  if (Platform.isAndroid) return 'Android';
  if (Platform.isIOS) return 'iOS';
  if (Platform.isWindows) return 'Windows';
  if (Platform.isMacOS) return 'macOS';
  if (Platform.isLinux) return 'Linux';
  return 'unknown';
}
