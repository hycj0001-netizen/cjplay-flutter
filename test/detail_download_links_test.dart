import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/ui/widgets/detail_action_dialogs.dart';

const _line = PlayLine(
  name: 'L1',
  episodes: [
    PlayEpisode(label: '第1集', url: 'https://cdn.example/1.m3u8'),
    PlayEpisode(label: '第2集', url: 'https://cdn.example/2.m3u8'),
  ],
);

Widget _host(VoidCallback onTap) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: onTap,
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester, VoidCallback onTap) async {
  await tester.pumpWidget(_host(onTap));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

class _ClipboardRecorder {
  String? copied;
}

Future<_ClipboardRecorder> _mockClipboardAndOpen(
  WidgetTester tester, {
  Future<String> Function(int index)? resolveUrl,
}) async {
  final record = _ClipboardRecorder();
  final messenger = TestDefaultBinaryMessengerBinding.instance;
  messenger.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        record.copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    },
  );
  addTearDown(() => messenger.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  await _open(
    tester,
    () => showDownloadDialog(
      tester.element(find.byType(Scaffold)),
      const ['第1集', '第2集'],
      line: _line,
      resolveUrl: resolveUrl,
    ),
  );
  return record;
}

void main() {
  group('复制地址的来源', () {
    test('直链源取详情里的真实地址', () async {
      final url = await resolveDownloadUrl(line: _line, index: 1);
      expect(url, 'https://cdn.example/2.m3u8');
    });

    test('需二次解析的源只认解析结果，不把 detail 的 id 当地址', () async {
      const line = PlayLine(
        name: 'L1',
        episodes: [PlayEpisode(label: '第1集', url: 'detail-id')],
      );
      var calls = 0;
      final url = await resolveDownloadUrl(
        line: line,
        index: 0,
        resolveUrl: (i) async {
          calls++;
          expect(i, 0);
          return 'https://cdn.example/real.m3u8';
        },
      );
      expect(calls, 1);
      expect(url, 'https://cdn.example/real.m3u8');
    });

    test('解析不出来给空串，不返回假地址', () async {
      final url = await resolveDownloadUrl(
        line: _line,
        index: 0,
        resolveUrl: (_) async => '',
      );
      expect(url, isEmpty);
    });
  });

  group('一键复制所有地址', () {
    test('直链源按集数取全部地址，无失败', () async {
      final result = await resolveAllDownloadUrls(count: 2, line: _line);
      expect(result.entries, [
        (index: 0, url: 'https://cdn.example/1.m3u8'),
        (index: 1, url: 'https://cdn.example/2.m3u8'),
      ]);
      expect(result.failed, 0);
    });

    test('二次解析的源逐集解析，失败的跳过并计数，保留原始集号', () async {
      final result = await resolveAllDownloadUrls(
        count: 3,
        line: const PlayLine(
          name: 'L1',
          episodes: [
            PlayEpisode(label: '第1集', url: 'id-1'),
            PlayEpisode(label: '第2集', url: 'id-2'),
            PlayEpisode(label: '第3集', url: 'id-3'),
          ],
        ),
        resolveUrl: (i) async => i == 1 ? '' : 'https://cdn.example/$i.m3u8',
      );
      expect(result.entries, [
        (index: 0, url: 'https://cdn.example/0.m3u8'),
        (index: 2, url: 'https://cdn.example/2.m3u8'),
      ]);
      expect(result.failed, 1);
    });
  });

  group('带剧集名的复制格式', () {
    test('每行「名称<TAB>URL」，成功条目按原始集号对应剧集名', () {
      final text = formatDownloadList(
        const ['第1集', '第2集', '第3集'],
        const [
          (index: 0, url: 'https://cdn.example/0.m3u8'),
          (index: 2, url: 'https://cdn.example/2.m3u8'),
        ],
      );
      expect(
        text,
        '第1集\thttps://cdn.example/0.m3u8\n'
        '第3集\thttps://cdn.example/2.m3u8',
      );
    });

    test('剧集名里的 TAB 与换行被压成空格，不破坏分隔格式', () {
      final text = formatDownloadList(
        const ['第1集\n特别篇', '第2集\t精剪'],
        const [
          (index: 0, url: 'https://cdn.example/0.m3u8'),
          (index: 1, url: 'https://cdn.example/1.m3u8'),
        ],
      );
      expect(
        text,
        '第1集 特别篇\thttps://cdn.example/0.m3u8\n'
        '第2集 精剪\thttps://cdn.example/1.m3u8',
      );
    });

    test('剧集名数量不足时回退为第N集，不越界', () {
      final text = formatDownloadList(
        const ['第1集'],
        const [(index: 5, url: 'https://cdn.example/5.m3u8')],
      );
      expect(text, '第6集\thttps://cdn.example/5.m3u8');
    });
  });

  testWidgets('弹框不展示链接，逐集复制仍写入剪贴板', (tester) async {
    final clipboard = await _mockClipboardAndOpen(tester);

    expect(find.textContaining('https://cdn.example'), findsNothing);
    expect(find.text('1. 第1集'), findsOneWidget);
    expect(find.text('复制全部'), findsOneWidget);
    expect(find.byTooltip('复制本集'), findsNWidgets(2));

    await tester.tap(find.byTooltip('复制本集').first);
    await tester.pumpAndSettle();
    expect(clipboard.copied, 'https://cdn.example/1.m3u8');
    expect(find.text('已复制地址'), findsOneWidget);
  });

  testWidgets('一键复制写入全部地址并按真实数量提示', (tester) async {
    final clipboard = await _mockClipboardAndOpen(tester);

    await tester.tap(find.text('复制全部'));
    await tester.pumpAndSettle();
    expect(
      clipboard.copied,
      '第1集\thttps://cdn.example/1.m3u8\n'
      '第2集\thttps://cdn.example/2.m3u8',
    );
    expect(find.text('已复制 2 个播放地址'), findsOneWidget);
  });

  testWidgets('部分解析失败时只复制成功的，提示真实失败数', (tester) async {
    final clipboard = await _mockClipboardAndOpen(
      tester,
      resolveUrl: (i) async => i == 0 ? 'https://cdn.example/real.m3u8' : '',
    );

    await tester.tap(find.text('复制全部'));
    await tester.pumpAndSettle();
    expect(clipboard.copied, '第1集\thttps://cdn.example/real.m3u8');
    expect(find.text('已复制 1 个播放地址，1 个解析失败'), findsOneWidget);
  });

  testWidgets('单集解析失败时不复制，明确提示换线路', (tester) async {
    String? copied;
    final messenger = TestDefaultBinaryMessengerBinding.instance;
    messenger.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() => messenger.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await _open(
      tester,
      () => showDownloadDialog(
        tester.element(find.byType(Scaffold)),
        const ['第1集'],
        line: _line,
        resolveUrl: (_) async => '',
      ),
    );

    await tester.tap(find.byTooltip('复制本集'));
    await tester.pumpAndSettle();
    expect(copied, isNull);
    expect(find.text('没有返回播放地址，请换一条线路'), findsOneWidget);
  });
}
