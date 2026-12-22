import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/ai/ai_repair.dart';
import 'package:lai_cui_ba/services/ai/playback_diagnose.dart';
import 'package:lai_cui_ba/ui/widgets/playback_diagnose_sheet.dart';

/// 诊断面板只呈现真能做的事：没配 Key 就明说，不发请求；配好了才收问题、
/// 显示大模型给出的结论和建议。
void main() {
  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openSheet(
    WidgetTester tester, {
    required AiRepairConfig config,
    PlaybackDiagnoseChat? chat,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showPlaybackDiagnoseSheet(
                  context,
                  config: config,
                  collect: () => const PlaybackDiagnoseContext(
                    title: '测试用例',
                    url: 'https://cdn.example.com/vod/1.m3u8?token=secret',
                    platform: 'Windows',
                    kernel: 'MPV (libmpv)',
                    decoderMode: 'hardware',
                    positionSeconds: 60,
                    durationSeconds: 120,
                    bufferSeconds: 70,
                    buffering: false,
                    log: 'tick pos=60s',
                  ),
                  chat: chat,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('unconfigured sheet is honest and offers no start button',
      (tester) async {
    viewport(tester);
    await openSheet(
      tester,
      config: const AiRepairConfig(baseUrl: '', model: '', apiKey: ''),
    );

    expect(find.text('AI 播放诊断'), findsOneWidget);
    expect(find.textContaining('还没有配置大模型'), findsOneWidget);
    expect(find.text('开始诊断'), findsNothing);
  });

  testWidgets('configured sheet runs the injected chat and shows the answer',
      (tester) async {
    viewport(tester);
    String? seenUser;
    await openSheet(
      tester,
      config: const AiRepairConfig(
        baseUrl: 'https://api.example.com/v1',
        model: 'test-model',
        apiKey: 'test-key',
      ),
      chat: (_, user) async {
        seenUser = user;
        return '**结论**\n缓冲略低。\n\n**建议**\n1. 换一条线路';
      },
    );

    await tester.enterText(find.byType(TextField), '播到 10 分钟开始卡');
    await tester.tap(find.text('开始诊断'));
    await tester.pumpAndSettle();

    expect(seenUser, contains('播到 10 分钟开始卡'));
    expect(seenUser, contains('tick pos=60s'));
    expect(seenUser, isNot(contains('secret')));
    expect(find.textContaining('缓冲略低'), findsOneWidget);
    expect(find.textContaining('换一条线路'), findsOneWidget);
    expect(find.text('换个问题再诊断'), findsOneWidget);
    expect(find.text('复制诊断结果'), findsOneWidget);
  });
}
