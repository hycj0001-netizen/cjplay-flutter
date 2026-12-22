import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/ai/ai_repair.dart';
import 'package:lai_cui_ba/services/ai/playback_diagnose.dart';

/// AI 播放诊断用真实播放状态，但绝不能把地址签名 / 请求头值交给大模型。
/// 这些用可注入的 chat 验证，不需要 Key、不需要网络。
void main() {
  const config = AiRepairConfig(
    baseUrl: 'https://api.example.com/v1',
    model: 'test-model',
    apiKey: 'test-key',
  );

  PlaybackDiagnoseContext contextWith({String log = ''}) {
    return PlaybackDiagnoseContext(
      title: '测试用例',
      url: 'https://cdn.example.com/vod/1.m3u8?token=secret&exp=123',
      platform: 'Windows',
      kernel: 'MPV (libmpv)',
      decoderMode: 'hardware',
      positionSeconds: 600,
      durationSeconds: 2400,
      bufferSeconds: 645,
      buffering: true,
      quality: '1080P',
      videoSize: '1920x1080',
      fps: '24',
      error: 'tcp: Connection failed',
      headerNames: const ['Referer', 'Authorization'],
      log: log,
    );
  }

  group('privacy', () {
    test('sanitizeUrl drops query, user info and fragment', () {
      expect(
        PlaybackDiagnoseContext.sanitizeUrl(
          'https://user:pass@cdn.example.com/vod/1.m3u8?token=secret#frag',
        ),
        'https://cdn.example.com/vod/1.m3u8',
      );
      expect(PlaybackDiagnoseContext.sanitizeUrl('/local/file.mkv'), '<非网络地址>');
    });

    test('payload keeps only host/path and header names', () {
      final payload = contextWith().toPayload();
      expect(payload['地址'], 'https://cdn.example.com/vod/1.m3u8');
      expect(payload['请求头名称'], contains('Authorization'));
      expect(payload.toString(), isNot(contains('secret')));
      expect(payload.toString(), isNot(contains('exp=123')));
    });

    test('log masks addresses too', () {
      final masked = PlaybackDiagnoseContext.sanitizeLog(
        'error: Failed to open https://cdn.example.com/vod/1.m3u8?token=secret\n'
        'tick pos=10s buf=12s',
      );
      expect(masked, contains('https://cdn.example.com/vod/1.m3u8'));
      expect(masked, isNot(contains('secret')));
      expect(masked, contains('tick pos=10s buf=12s'));
    });
  });

  test('log buffer keeps only the newest lines', () {
    final buffer = PlaybackLogBuffer(maxLines: 3);
    for (var i = 0; i < 5; i++) {
      buffer.add('tick $i');
    }
    expect(buffer.lines, ['tick 2', 'tick 3', 'tick 4']);
    buffer.add('   ');
    expect(buffer.lines.length, 3);
  });

  test('unconfigured session refuses without calling chat', () async {
    var called = false;
    final session = PlaybackDiagnoseSession(
      config: const AiRepairConfig(baseUrl: '', model: '', apiKey: ''),
      chat: (_, __) {
        called = true;
        return Future.value('不应发生');
      },
    );
    final result = await session.run(
      problem: '卡',
      context: contextWith(),
    );
    expect(result.ok, isFalse);
    expect(result.error, contains('设置 → AI 大模型'));
    expect(called, isFalse);
  });

  test('chat seam answer passes through with real context in the request',
      () async {
    String? seenSystem;
    String? seenUser;
    final session = PlaybackDiagnoseSession(
      config: config,
      chat: (system, user) async {
        seenSystem = system;
        seenUser = user;
        return '**结论**\n缓冲略低。\n\n**建议**\n1. 换线路';
      },
    );

    final result = await session.run(
      problem: '播到 10 分钟开始卡',
      context: contextWith(log: 'tick pos=600s buf=645s buffering=true'),
    );

    expect(result.ok, isTrue);
    expect(result.markdown, contains('**结论**'));
    expect(result.markdown, contains('1. 换线路'));
    expect(seenSystem, contains('MPV（libmpv）作为唯一播放内核'));
    expect(seenSystem, contains('不要编造'));
    expect(seenSystem, isNot(contains('ExoPlayer')));
    expect(seenUser, contains('【来催吧 播放诊断】'));
    expect(seenUser, contains('播到 10 分钟开始卡'));
    expect(seenUser, contains('tick pos=600s buf=645s buffering=true'));
    expect(seenUser, contains('"进度秒":600'));
    expect(seenUser, isNot(contains('secret')));
    expect(result.payload, seenUser);
  });

  test('empty answer and chat failure are reported, not shown as success',
      () async {
    final empty = PlaybackDiagnoseSession(
      config: config,
      chat: (_, __) async => '   ',
    );
    final emptyResult = await empty.run(
      problem: '',
      context: contextWith(),
    );
    expect(emptyResult.ok, isFalse);
    expect(emptyResult.error, contains('没有给出诊断内容'));

    final failing = PlaybackDiagnoseSession(
      config: config,
      chat: (_, __) => Future.error(StateError('network down')),
    );
    final failed = await failing.run(
      problem: '',
      context: contextWith(),
    );
    expect(failed.ok, isFalse);
    expect(failed.error, contains('network down'));
    expect(failed.payload, isNotEmpty);
  });
}
