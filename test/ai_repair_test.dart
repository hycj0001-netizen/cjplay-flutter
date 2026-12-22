import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/ai/ai_repair.dart';
import 'package:lai_cui_ba/services/ai/repair_toolbox.dart';

/// AI 修复不是空壳：模型给的工具调用必须真的落到副本上、真的拿到工具结果，
/// 不确定的替换必须拒绝，确认前后不能改到原文件。这些用假 chat / 假请求验证，
/// 不需要 Key、不需要网络。
void main() {
  const config = AiRepairConfig(
    baseUrl: 'https://api.example.com/v1',
    model: 'test-model',
    apiKey: 'test-key',
  );

  Map<String, dynamic> toolCall(
    String id,
    String name,
    Map<String, dynamic> args,
  ) =>
      {
        'choices': [
          {
            'message': {
              'content': '',
              'tool_calls': [
                {
                  'id': id,
                  'type': 'function',
                  'function': {
                    'name': name,
                    'arguments': jsonEncode(args),
                  },
                },
              ],
            },
          },
        ],
      };

  Directory tempDir() {
    final dir = Directory.systemTemp.createTempSync('lcb-ai-repair-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    return dir;
  }

  group('toolbox', () {
    test('read and search work on the working copy', () async {
      final toolbox = RepairToolbox(
        filePath: 'unused.py',
        code: 'A = 1\nB = 2\nA = 3\n',
      );

      final read = await toolbox.call('read_source', {'start': 2, 'count': 1});
      expect(read, contains('2: B = 2'));
      expect(read, isNot(contains('1: A = 1')));

      final found = await toolbox.call('search_source', {'pattern': 'A = '});
      expect(found, contains('1: A = 1'));
      expect(found, contains('3: A = 3'));
    });

    test('edit_source refuses an ambiguous match instead of guessing', () async {
      final toolbox = RepairToolbox(
        filePath: 'unused.py',
        code: 'url = "old.com"\nurl = "old.com"\n',
      );

      final result = await toolbox.call('edit_source', {
        'old_text': '"old.com"',
        'new_text': '"new.com"',
      });

      expect(result, contains('出现了多次'));
      expect(toolbox.code, 'url = "old.com"\nurl = "old.com"\n');
      expect(toolbox.changed, isFalse);
    });

    test('edit_source changes the copy only, and restore reverts it', () async {
      final toolbox = RepairToolbox(
        filePath: 'unused.py',
        code: 'url = "old.com"',
      );

      await toolbox.call('edit_source', {
        'old_text': '"old.com"',
        'new_text': '"new.com"',
      });
      expect(toolbox.code, 'url = "old.com"'.replaceAll('old.com', 'new.com'));
      expect(toolbox.changed, isTrue);

      toolbox.restore();
      expect(toolbox.code, 'url = "old.com"');
      expect(toolbox.changed, isFalse);
    });

    test('spider and http seams are really invoked, not stubbed', () async {
      final calls = <String>[];
      final toolbox = RepairToolbox(
        filePath: 'unused.py',
        code: '',
        spiderCall: (method, args) async {
          calls.add('spider:$method');
          return 'HOME-OK';
        },
        httpRequest: (uri, method, headers, body) async {
          calls.add('http:$method:${uri.host}');
          return 'HTTP 200\nPAGE';
        },
      );

      final spider = await toolbox.call('call_spider', {'method': 'home'});
      final http = await toolbox.call('http_request', {
        'url': 'https://example.com/index',
        'method': 'POST',
      });

      expect(spider, 'HOME-OK');
      expect(http, contains('PAGE'));
      expect(calls, ['spider:home', 'http:POST:example.com']);
    });

    test('apply writes the backup first and keeps the original recoverable',
        () async {
      final dir = tempDir();
      final source = File('${dir.path}${Platform.pathSeparator}spider.py')
        ..writeAsStringSync('url = "old.com"');
      final toolbox = RepairToolbox(
        filePath: source.path,
        code: source.readAsStringSync(),
      );
      await toolbox.call('edit_source', {
        'old_text': '"old.com"',
        'new_text': '"new.com"',
      });
      final backupPath = '${dir.path}${Platform.pathSeparator}backup.py';

      final backup = await toolbox.applyToSource(backupPath: backupPath);

      expect(backup.existsSync(), isTrue);
      expect(backup.readAsStringSync(), 'url = "old.com"');
      expect(source.readAsStringSync(), 'url = "new.com"');
    });
  });

  group('session', () {
    test('runs tool calls, feeds results back, then finishes on finish()',
        () async {
      final toolbox = RepairToolbox(
        filePath: 'unused.py',
        code: 'url = "old.com"',
      );
      final rounds = <int>[];
      final sent = <List<Map<String, dynamic>>>[];

      Future<Map<String, dynamic>> chat(
        List<Map<String, dynamic>> messages,
        List<Map<String, dynamic>> tools,
      ) async {
        sent.add(messages);
        rounds.add(messages.length);
        if (rounds.length == 1) {
          return toolCall('c1', 'edit_source', {
            'old_text': '"old.com"',
            'new_text': '"new.com"',
          });
        }
        expect(
          messages.last,
          isA<Map<String, dynamic>>()
              .having((m) => m['role'], 'role', 'tool')
              .having((m) => m['tool_call_id'], 'id', 'c1')
              .having((m) => m['content'], 'result', contains('已修改副本')),
        );
        return toolCall('c2', 'finish', {'summary': '换了域名，已验证'});
      }

      final result = await AiRepairSession(
        config: config,
        toolbox: toolbox,
        chat: chat,
      ).run(goal: '修好搜索', sourceName: '测试源');

      expect(result.ok, isTrue);
      expect(result.summary, '换了域名，已验证');
      expect(result.changed, isTrue);
      expect(toolbox.code, contains('new.com'));
      expect(result.steps.map((s) => s.title), contains('edit_source'));
      expect(result.steps.map((s) => s.title), contains('edit_source 返回'));
      expect(sent.length, 2);
    });

    test('refuses to start without a configured model', () async {
      var called = false;
      final result = await AiRepairSession(
        config: const AiRepairConfig(baseUrl: '', model: '', apiKey: ''),
        toolbox: RepairToolbox(filePath: 'unused.py', code: ''),
        chat: (_, __) async {
          called = true;
          return {};
        },
      ).run(goal: '', sourceName: '测试源');

      expect(called, isFalse);
      expect(result.ok, isFalse);
      expect(result.error, contains('还没有配置大模型'));
    });

    test('a tool failure is reported instead of silently continuing', () async {
      var round = 0;
      final result = await AiRepairSession(
        config: config,
        toolbox: RepairToolbox(filePath: 'unused.py', code: ''),
        chat: (_, __) async {
          round++;
          if (round == 1) {
            return toolCall('c1', 'call_spider', {'method': 'home'});
          }
          return toolCall('c2', 'finish', {'summary': '其实没跑起来'});
        },
      ).run(goal: '', sourceName: '测试源');

      expect(result.summary, '其实没跑起来');
      expect(
        result.steps.any(
          (s) => s.kind == 'result' && s.detail.contains('运行时没有装配'),
        ),
        isTrue,
      );
    });

    test('stops after the round cap so a looping model cannot burn credits',
        () async {
      var rounds = 0;
      final result = await AiRepairSession(
        config: config,
        toolbox: RepairToolbox(filePath: 'unused.py', code: ''),
        chat: (_, __) async {
          rounds++;
          return toolCall('c$rounds', 'read_source', {});
        },
      ).run(goal: '', sourceName: '测试源');

      expect(rounds, AiRepairSession.maxRounds);
      expect(result.ok, isFalse);
      expect(result.error, contains('轮上限'));
    });

    test('a model without tool calls is rejected, not presented as success',
        () async {
      final result = await AiRepairSession(
        config: config,
        toolbox: RepairToolbox(filePath: 'unused.py', code: ''),
        chat: (_, __) async => {
          'choices': [
            {'message': {'content': '我修好了'}},
          ],
        },
      ).run(goal: '', sourceName: '测试源');

      expect(result.ok, isFalse);
      expect(result.error, contains('没有给出工具调用'));
      expect(result.summary, isEmpty);
    });
  });
}
