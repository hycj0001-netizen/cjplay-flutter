import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/detail_action_dialogs.dart';

Widget _host(VoidCallback onTap) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: ElevatedButton(onPressed: onTap, child: const Text('open')),
    ),
  ),
);

Future<void> _open(WidgetTester tester, VoidCallback onTap) async {
  await tester.pumpWidget(_host(onTap));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('手机宽度下载弹框：全部加入缓存并保留复制入口', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <(String, String, String, Map<String, String>)>[];
    await _open(tester, () {
      showDownloadDialog(
        tester.element(find.byType(Scaffold)),
        ['第1集', '第2集'],
        title: '测试剧',
        headers: const {'X-Test': 'yes'},
        resolveUrl: (i) async => 'https://cdn.test/ep${i + 1}.m3u8',
        onEnqueue: (title, episode, url, headers) async {
          calls.add((
            title,
            episode,
            url,
            Map<String, String>.from(headers),
          ));
        },
      );
    });
    expect(find.byKey(downloadDialogShellKey), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);
    expect(find.byTooltip('复制本集'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('download_add_cache_all')), findsOneWidget);
    expect(find.text('全部加入缓存'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('download_add_cache_all')));
    await tester.pumpAndSettle();
    expect(calls.length, 2);
    expect(calls[0].$1, '测试剧');
    expect(calls[0].$2, '第1集');
    expect(calls[0].$3, 'https://cdn.test/ep1.m3u8');
    expect(calls[0].$4, {'X-Test': 'yes'});
    expect(calls[1].$2, '第2集');
    expect(calls[1].$3, 'https://cdn.test/ep2.m3u8');
    expect(find.text('已加入缓存队列 2 集'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('download_episode_1')));
    await tester.pumpAndSettle();
    expect(calls.length, 3);
    expect(calls[2].$2, '第2集');
    expect(find.text('已加入缓存：第2集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('部分集解析失败时按真实成功数与失败数提示', (tester) async {
    final calls = <String>[];
    await _open(tester, () {
      showDownloadDialog(
        tester.element(find.byType(Scaffold)),
        ['第1集', '第2集'],
        title: '半失败剧',
        resolveUrl: (i) async => i == 0 ? 'https://cdn.test/ok.m3u8' : '',
        onEnqueue: (title, episode, url, headers) async {
          calls.add(episode);
        },
      );
    });
    await tester.tap(find.byKey(const ValueKey('download_add_cache_all')));
    await tester.pumpAndSettle();
    expect(calls, ['第1集']);
    expect(find.text('已加入缓存队列 1 集，1 集解析失败'), findsOneWidget);
  });

  testWidgets('全部地址为空时不入队并提示换线路', (tester) async {
    final calls = <String>[];
    await _open(tester, () {
      showDownloadDialog(
        tester.element(find.byType(Scaffold)),
        ['第1集'],
        title: '空地址剧',
        resolveUrl: (i) async => '',
        onEnqueue: (title, episode, url, headers) async {
          calls.add(episode);
        },
      );
    });
    await tester.tap(find.byKey(const ValueKey('download_add_cache_all')));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.text('没有返回播放地址，请换一条线路'), findsOneWidget);
  });
}
