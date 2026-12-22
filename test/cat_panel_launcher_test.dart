import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/cat_panel.dart';
import 'package:lai_cui_ba/ui/cat_panel_launcher.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

Future<BuildContext> _hostContext(WidgetTester tester) async {
  await tester.pumpWidget(
    _wrap(const SizedBox.expand(key: ValueKey('host'))),
  );
  return tester.element(find.byKey(const ValueKey('host')));
}

/// showRemoteDialog completes only when the user dismisses it, so start it
/// without awaiting, let a frame render, assert, then tap 知道了 to finish.
void main() {
  testWidgets('resolved panel URL is handed to the browser launcher', (
    tester,
  ) async {
    final context = await _hostContext(tester);
    final opened = <Uri>[];

    final done = presentCatPanelTarget(
      context,
      target: CatPanelTarget(Uri.parse('http://127.0.0.1:2334/website')),
      launcher: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await tester.pump();
    await done;

    expect(opened, <Uri>[Uri.parse('http://127.0.0.1:2334/website')]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed launch leaves the URL for manual opening', (tester) async {
    final context = await _hostContext(tester);

    final done = presentCatPanelTarget(
      context,
      target: CatPanelTarget(Uri.parse('http://127.0.0.1:2334/website')),
      launcher: (_) async => false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('猫源配置网页'), findsOneWidget);
    expect(
      find.textContaining(
        '请手动访问 http://127.0.0.1:2334/website 登录网盘后重试',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('知道了'));
    await tester.pump();
    await done;
  });

  testWidgets('no target explains honestly and never launches', (tester) async {
    final context = await _hostContext(tester);
    var launches = 0;

    final done = presentCatPanelTarget(
      context,
      target: const CatPanelTarget(null, reason: '没有已加载的猫源'),
      launcher: (_) async {
        launches++;
        return true;
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('没有已加载的猫源'), findsOneWidget);
    expect(launches, 0);
    expect(find.text('知道了'), findsOneWidget);

    await tester.tap(find.text('知道了'));
    await tester.pump();
    await done;
  });
}
