import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/comments_dialog.dart';
import 'package:lai_cui_ba/ui/widgets/kernel_dialog.dart';

Widget _host(VoidCallback onTap) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: ElevatedButton(onPressed: onTap, child: const Text('open')),
    ),
  ),
);

void main() {
  testWidgets('默认播放内核弹框按 1.1.9 列出 MPV / MDK 且当前 MPV', (tester) async {
    await tester.pumpWidget(
      _host(() => showKernelDialog(tester.element(find.byType(Scaffold)))),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('默认播放内核'), findsOneWidget);
    expect(find.text('MPV'), findsOneWidget);
    expect(find.text('MDK'), findsOneWidget);
    expect(find.text('ExoPlayer'), findsNothing);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.tap(find.text('MDK'));
    await tester.pumpAndSettle();
    expect(find.text('MDK 内核尚未接入，当前仍用 MPV'), findsOneWidget);
  });

  testWidgets('评论抽屉只有原版外壳和诚实的空态', (tester) async {
    await tester.pumpWidget(
      _host(() => showCommentsDialog(tester.element(find.byType(Scaffold)))),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('评论'), findsOneWidget);
    expect(find.byKey(commentsDialogShellKey), findsOneWidget);
    expect(find.byKey(commentsDialogCloseKey), findsOneWidget);
    expect(find.text('Bangumi'), findsOneWidget);
    expect(find.text('豆瓣'), findsOneWidget);
    expect(find.text('热度'), findsOneWidget);
    expect(find.text('时间'), findsOneWidget);
    expect(find.text('还没有人评论'), findsOneWidget);
    expect(find.textContaining('读取评论不需要登录。'), findsOneWidget);
    expect(find.textContaining('查找作品'), findsNothing);
    expect(find.textContaining('不显示未经核实的内容'), findsNothing);
  });
}
