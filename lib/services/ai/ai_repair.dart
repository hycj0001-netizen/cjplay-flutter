import 'dart:convert';
import 'dart:io';

/// AI 修复完善：用用户自己配的 OpenAI 兼容接口做 Function Calling，
/// 在副本上改 Py 源、现场运行验证，确认后才写回原文件。
///
/// 1.1.9 明文的完整工作方法：先跑主流程定位问题 → 用 http_request 看网站
/// 现状 → read_source/search_source 找代码 → edit_source 做最小修改 →
/// 再跑一遍验证 → finish 用简体中文总结。改的是副本，原代码留一份可恢复。
///
/// 这里不内置任何 Key、不猜模型；未配置就明确拒绝，Key 不进备份。

class AiRepairConfig {
  const AiRepairConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
  });

  final String baseUrl;
  final String model;
  final String apiKey;

  bool get ready => apiKey.trim().isNotEmpty && baseUrl.trim().isNotEmpty;
}

/// 一次工具调用，按 OpenAI chat/completions 的 `tool_calls` 形状保存。
class AiRepairToolCall {
  const AiRepairToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

  final String id;
  final String name;
  final Map<String, dynamic> arguments;
}

/// UI 时间线上的一步：调用工具、工具结果、AI 的话、错误。
class AiRepairStep {
  const AiRepairStep({
    required this.title,
    required this.detail,
    required this.kind,
  });

  /// `call` / `result` / `message` / `error` / `finish`
  final String kind;
  final String title;
  final String detail;
}

class AiRepairResult {
  const AiRepairResult({
    required this.steps,
    this.summary = '',
    this.error,
    this.code = '',
    this.changed = false,
  });

  final List<AiRepairStep> steps;
  final String summary;
  final String? error;
  final String code;
  final bool changed;

  bool get ok => error == null;
}

/// 工具执行口。生产实现直接操作副本文件；测试可用假实现验证循环。
abstract class AiRepairToolbox {
  /// 执行一个工具，返回给模型的文本结果。
  Future<String> call(String name, Map<String, dynamic> args);

  /// 当前副本代码（会话结束时写回用）。
  String get code;

  /// 副本是否真的被改过。
  bool get changed;

  /// 放弃副本改动。
  void restore();
}

/// Function Calling 的 chat 请求 seam。返回完整的 response JSON。
typedef AiRepairChat =
    Future<Map<String, dynamic>> Function(
      List<Map<String, dynamic>> messages,
      List<Map<String, dynamic>> tools,
    );

/// 一次 AI 修复会话。
class AiRepairSession {
  AiRepairSession({
    required this.config,
    required this.toolbox,
    AiRepairChat? chat,
  }) : _chat = chat ?? ((messages, tools) => _defaultHttpChat(config, messages, tools));

  final AiRepairConfig config;
  final AiRepairToolbox toolbox;
  final AiRepairChat _chat;

  /// 原版提示词：现场运行、最小修改、验证到底、无法修复就照实说。
  /// 工具名与 1.1.9 明文一致，方便对照。
  static const systemPrompt = '''
你是一个 TVBox Python 爬虫源（"Py 源"）的调试与修复助手，运行在播放器 App「来催吧」里。

用户导入的 Py 源经常因为网站改版、换域名、接口参数变化、加了校验等原因失效；你的任务是用提供的工具在这台设备上**现场运行**这个源，找出问题并修改代码，再运行验证，直到达到用户的目标。

源的约定（与 TVBox / FongMi / PyramidStore 一致）：文件里有 `class Spider(Spider)`，基类提供 fetch/post/html/regStr/removeHtmlTags/getProxyUrl/log 等；宿主依次调用 init(extend)、homeContent(filter)、categoryContent(tid, pg, filter, extend)、searchContent(key, quick, pg)、detailContent([id])、playerContent(flag, id, vipFlags)。

工作方法：
1. 先跑一遍主流程定位问题：call_spider 的 home / category / detail / player，以及 search。
2. 出错时看 traceback 和 log；需要时用 http_request 直接请求网站，看页面 / 接口现在长什么样（域名是否换了、返回结构是否变了、是否需要请求头）。
3. 用 search_source / read_source 找到相关代码，用 edit_source 做**尽量小**的修改（old_text 必须和原文一字不差、在文件里只出现一次）。
4. 改完再用同样的调用验证；确认修好（或确认无法修好）后调用 finish，用简体中文写清楚：发现了什么问题、改了什么、哪些已验证、还剩什么问题。
   如果问题出在网站本身（服务器挂了、内容下架、地区限制、需要付费 / 登录、内容加密）或无法修复，也照实说明，不要硬改。

规则：
- 每次调用工具都是真实请求，别重复做没意义的调用；一次只做一件事，结果出来再决定下一步。
- 不要删除源原有的功能，不要加入与修复无关的代码；不要加入收集用户数据、执行系统命令、下载执行未知代码之类的东西。
- 不要帮源绕过付费、会员、DRM 加密或平台的访问控制；遇到这类情况说明原因即可。
- 回答和 finish 的总结都用简体中文，简洁。
''';

  /// OpenAI Function Calling 工具定义。描述与 1.1.9 明文一致。
  static const tools = <Map<String, dynamic>>[
    {
      'type': 'function',
      'function': {
        'name': 'call_spider',
        'description': '现场运行这个源的一个方法，返回真实结果或 traceback。用来定位问题、验证修复。',
        'parameters': {
          'type': 'object',
          'properties': {
            'method': {
              'type': 'string',
              'enum': ['home', 'category', 'detail', 'search', 'player'],
            },
            'tid': {'type': 'string', 'description': 'category 的分类 id'},
            'page': {'type': 'string', 'description': '页码，默认 1'},
            'keyword': {'type': 'string', 'description': 'search 的关键词'},
            'id': {'type': 'string', 'description': 'detail / player 的条目 id 或播放地址'},
          },
          'required': ['method'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'http_request',
        'description': '直接请求一个网址，查看网站 / 接口现在返回什么。',
        'parameters': {
          'type': 'object',
          'properties': {
            'url': {'type': 'string'},
            'method': {'type': 'string', 'enum': ['GET', 'POST'], 'default': 'GET'},
            'headers': {'type': 'object'},
            'body': {'type': 'string'},
          },
          'required': ['url'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'search_source',
        'description': '在源码里搜索文本或正则，返回命中的行号和行内容。',
        'parameters': {
          'type': 'object',
          'properties': {
            'pattern': {'type': 'string'},
            'regex': {'type': 'boolean', 'default': false},
          },
          'required': ['pattern'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'read_source',
        'description': '读源码片段；start / count 省略时返回全文。',
        'parameters': {
          'type': 'object',
          'properties': {
            'start': {'type': 'integer'},
            'count': {'type': 'integer'},
          },
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'edit_source',
        'description': '在副本里做一次精确替换。old_text 必须与原文一字不差且只出现一次。',
        'parameters': {
          'type': 'object',
          'properties': {
            'old_text': {'type': 'string'},
            'new_text': {'type': 'string'},
          },
          'required': ['old_text', 'new_text'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'finish',
        'description': '结束这次修复，给出总结（发现的问题、做的修改、验证结果、遗留问题）。',
        'parameters': {
          'type': 'object',
          'properties': {
            'summary': {'type': 'string'},
          },
          'required': ['summary'],
        },
      },
    },
  ];

  /// 轮次上限：防止模型反复空转烧掉用户的额度。
  static const maxRounds = 24;

  Future<AiRepairResult> run({
    required String goal,
    required String sourceName,
    void Function(AiRepairStep)? onStep,
  }) async {
    final steps = <AiRepairStep>[];
    void emit(AiRepairStep step) {
      steps.add(step);
      onStep?.call(step);
    }

    if (!config.ready) {
      const error = '还没有配置大模型：到 设置 → AI 大模型 填好服务商、API Key 和模型后再来。';
      emit(const AiRepairStep(kind: 'error', title: '无法开始', detail: error));
      return AiRepairResult(steps: steps, error: error);
    }

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
      {
        'role': 'user',
        'content': goal.trim().isEmpty
            ? '目标：全面检查这个源，找出问题并修好。源名：$sourceName'
            : '目标：${goal.trim()}。源名：$sourceName',
      },
    ];

    for (var round = 0; round < maxRounds; round++) {
      final Map<String, dynamic> response;
      try {
        response = await _chat(messages, tools);
      } on Object catch (error) {
        final text = '$error';
        emit(AiRepairStep(kind: 'error', title: '大模型请求失败', detail: text));
        return AiRepairResult(steps: steps, error: text, code: toolbox.code, changed: toolbox.changed);
      }

      final choices = response['choices'];
      final first = choices is List && choices.isNotEmpty ? choices.first : null;
      final message = first is Map ? first['message'] : null;
      if (message is! Map) {
        const error = '大模型没有返回内容';
        emit(const AiRepairStep(kind: 'error', title: '无法继续', detail: error));
        return AiRepairResult(steps: steps, error: error, code: toolbox.code, changed: toolbox.changed);
      }

      final content = message['content'] is String ? message['content'] as String : '';
      if (content.trim().isNotEmpty) {
        emit(AiRepairStep(kind: 'message', title: 'AI', detail: content.trim()));
      }

      final rawCalls = message['tool_calls'];
      final calls = <AiRepairToolCall>[];
      if (rawCalls is List) {
        for (final raw in rawCalls) {
          if (raw is! Map) continue;
          final function = raw['function'];
          if (function is! Map) continue;
          final name = '${function['name'] ?? ''}';
          final argsRaw = function['arguments'];
          Map<String, dynamic> args = {};
          if (argsRaw is String && argsRaw.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(argsRaw);
              if (decoded is Map) args = Map<String, dynamic>.from(decoded);
            } on Object {
              args = {};
            }
          } else if (argsRaw is Map) {
            args = Map<String, dynamic>.from(argsRaw);
          }
          calls.add(AiRepairToolCall(
            id: '${raw['id'] ?? 'call-$round-${calls.length}'}',
            name: name,
            arguments: args,
          ));
        }
      }

      if (calls.isEmpty) {
        // 模型没调工具也没 finish：把它当成总结，但标明未经工具验证。
        const error = '大模型没有给出工具调用，修复没有真正执行。';
      emit(const AiRepairStep(kind: 'error', title: '无法继续', detail: error));
      return AiRepairResult(steps: steps, error: error, code: toolbox.code, changed: toolbox.changed);
      }

      messages.add(<String, dynamic>{
        'role': 'assistant',
        'content': content,
        'tool_calls': [
          for (final call in calls)
            {
              'id': call.id,
              'type': 'function',
              'function': {
                'name': call.name,
                'arguments': jsonEncode(call.arguments),
              },
            },
        ],
      });

      for (final call in calls) {
        if (call.name == 'finish') {
          final summary = '${call.arguments['summary'] ?? ''}'.trim();
          emit(AiRepairStep(kind: 'finish', title: '修复总结', detail: summary));
          return AiRepairResult(
            steps: steps,
            summary: summary,
            code: toolbox.code,
            changed: toolbox.changed,
          );
        }

        final compact = call.arguments.entries
            .map((entry) => '${entry.key}=${_short('${entry.value}')}')
            .join('，');
        emit(AiRepairStep(
          kind: 'call',
          title: call.name,
          detail: compact.isEmpty ? '（无参数）' : compact,
        ));

        String result;
        try {
          result = await toolbox.call(call.name, call.arguments);
        } on Object catch (error) {
          result = '工具执行失败：$error';
        }
        emit(AiRepairStep(kind: 'result', title: '${call.name} 返回', detail: _short(result, limit: 2000)));
        messages.add(<String, dynamic>{
          'role': 'tool',
          'tool_call_id': call.id,
          'content': result,
        });
      }
    }

    final error = '达到 $maxRounds 轮上限，已停止，避免继续消耗额度。副本里的改动没有写回。'; // ignore: prefer_const_declarations
    emit(AiRepairStep(kind: 'error', title: '修复未结束', detail: error));
    return AiRepairResult(steps: steps, error: error, code: toolbox.code, changed: toolbox.changed);
  }

  static String _short(String text, {int limit = 160}) {
    final flat = text.replaceAll('\n', ' ').trim();
    return flat.length <= limit ? flat : '${flat.substring(0, limit)}…';
  }

  /// 默认 chat：OpenAI 兼容 chat/completions，带 tools。
  static Future<Map<String, dynamic>> _defaultHttpChat(
    AiRepairConfig config,
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> toolDefs,
  ) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    final uri = Uri.parse(
      '${config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '')}/chat/completions',
    );
    final body = jsonEncode({
      'model': config.model.trim().isEmpty ? 'gpt-4o-mini' : config.model.trim(),
      'temperature': 0.2,
      'messages': messages,
      'tools': toolDefs,
      'tool_choice': 'auto',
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
      if (response.statusCode == 400 && raw.contains('tool')) {
        throw const FormatException('这个模型不支持工具调用（Function Calling），请换一个模型');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException('大模型请求失败，HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('大模型返回格式不对');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('连不上大模型接口，检查地址和网络：$error');
    } finally {
      client.close();
    }
  }
}
