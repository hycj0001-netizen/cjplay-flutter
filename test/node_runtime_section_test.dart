import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/node_channel.dart';
import 'package:lai_cui_ba/ui/pages/settings_page.dart';

void main() {
  Map<String, dynamic> nodeState({
    required bool installed,
    bool supported = true,
  }) =>
      {
        'installed': installed,
        'abi': 'arm64-v8a',
        'supported': supported,
        'version': '18.20.4',
        'size': 62475584,
        'running': false,
        'error': null,
      };

  Future<int> pumpAndTap(WidgetTester tester, Map<String, dynamic> state) async {
    var downloads = 0;
    final channel = NodeChannel(
      invoke: <T>(method, [args]) async {
        if (method == 'state') return state as T;
        throw UnsupportedError(method);
      },
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: nodeRuntimeSection(
          channel: channel,
          download: () async {
            downloads++;
            return channel.state();
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // 动作行现在是「下载并安装」；状态行（Node.js 18.20.4）是只读的。
    final action = find.text('下载并安装');
    if (action.evaluate().isNotEmpty) {
      await tester.tap(action);
      await tester.pumpAndSettle();
    }
    return downloads;
  }

  testWidgets('已安装时动作行是卸载，不再重复下载', (tester) async {
    final downloads = await pumpAndTap(
      tester,
      nodeState(installed: true),
    );
    expect(downloads, 0, reason: '重复点已安装的 row 不应白下 55 MB');
    expect(find.text('已安装'), findsOneWidget);
    expect(find.text('卸载并删除'), findsOneWidget);
    expect(find.text('下载并安装'), findsNothing);
  });

  testWidgets('未安装时点下载并安装只下载一次', (tester) async {
    final downloads = await pumpAndTap(
      tester,
      nodeState(installed: false),
    );
    expect(downloads, 1);
    expect(find.text('未安装'), findsOneWidget);
  });

  testWidgets('架构不支持时保留说明，隐藏安装入口', (tester) async {
    var downloads = 0;
    final state = nodeState(installed: false, supported: false);
    final channel = NodeChannel(
      invoke: <T>(method, [args]) async {
        if (method == 'state') return state as T;
        throw UnsupportedError(method);
      },
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: nodeRuntimeSection(
          channel: channel,
          download: () async {
            downloads++;
            return channel.state();
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 状态行保留，如实标出「不支持」；环境说明与能不能装无关，仍展示。
    expect(find.text('Node.js 18.20.4'), findsOneWidget);
    expect(find.text('不支持'), findsOneWidget);
    expect(find.textContaining('猫源（地址常是'), findsOneWidget);
    // 只有真正装不了的部分隐藏：分组标签、地址框、三个入口、底部说明。
    expect(find.text('安装'), findsNothing);
    expect(find.textContaining('releases/download'), findsNothing);
    expect(find.text('下载并安装'), findsNothing);
    expect(find.text('从文件安装'), findsNothing);
    expect(find.text('复制官方下载地址'), findsNothing);
    expect(find.textContaining('国内可能要代理'), findsNothing);
    expect(downloads, 0);
  });
}
