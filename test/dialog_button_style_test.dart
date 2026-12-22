import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/ui/widgets/lcb_dialog_shell.dart';

void main() {
  testWidgets('统一弹框按钮使用 1.1.9 的颜色、高度和圆角', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: LcbDialogButton(label: '确定', onPressed: null),
          ),
        ),
      ),
    );

    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    final style = button.style!;
    expect(style.backgroundColor!.resolve({}), const Color(0xFF9186C2));
    expect(style.foregroundColor!.resolve({}), Colors.white);
    final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(12));
    expect(tester.getRect(find.byType(LcbDialogButton)).height, 50);
    expect(find.text('确定'), findsOneWidget);
  });
}
