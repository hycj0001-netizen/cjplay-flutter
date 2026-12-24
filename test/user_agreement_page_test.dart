import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

void main() {
  testWidgets('设置 → 用户协议打开 LaiCuiBa 九节子页，逐级返回', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('用户协议'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('用户协议'));
    await tester.pumpAndSettle();

    expect(find.text('最后更新：2026-12-04'), findsOneWidget);
    for (final title in [
      '1. 接受条款',
      '2. 服务说明',
      '3. 用户责任',
      '4. 禁止用途',
      '5. 知识产权',
      '6. 第三方服务与数据来源',
      '7. 免责声明',
      '8. 责任限制',
      '9. 协议变更',
    ]) {
      expect(find.text(title), findsOneWidget, reason: '缺少 $title');
    }

    expect(
      find.text(
        '安装或使用来催吧（LaiCuiBa）即视为您已阅读并同意本协议。若您不接受其中任何条款，请停止使用。',
      ),
      findsOneWidget,
    );
    expect(
      find.text('向无关人员共享账号或访问凭据'),
      findsOneWidget,
    );
    expect(
      find.text(
        '本协议可能随版本更新而调整。更新后的条款会在应用内展示；继续使用来催吧，即表示您接受修改后的内容。',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('BieCuiLe'), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('匿名启动统计'), findsOneWidget);
    expect(find.text('1. 接受条款'), findsNothing);
  });
}
