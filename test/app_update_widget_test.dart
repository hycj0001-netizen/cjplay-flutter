// 启动自动检查的开关必须真的画出来、点得动、能持久化。
// 之前只传了 toggleValue/onToggle 而漏了 toggle: true，_Row 因此既不画开关
// 也不调用 onToggle —— 这个测试就是那条回归的反证。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/app_info.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  testWidgets('startup auto-check renders a real switch and persists flips',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1040);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 900));

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    // 版本更新入口已经挪到底部版本号上，滚到版本号再点。
    await tester.scrollUntilVisible(
      find.textContaining(LcbAppInfo.version),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(LcbAppInfo.version));
    await tester.pumpAndSettle();

    expect(find.text('启动时自动检查'), findsOneWidget,
        reason: '开关必须在「版本更新」子页里可见');
    // 项目里的开关是自绘 _Switch（50x30 AnimatedContainer），不是 CupertinoSwitch。
    final row = find.ancestor(
      of: find.text('启动时自动检查'),
      matching: find.bySubtype<GestureDetector>(),
    );
    final switchFinder = find.descendant(
      of: row,
      matching: find.byWidgetPredicate(
        (w) =>
            w is AnimatedContainer &&
            w.duration == const Duration(milliseconds: 160),
      ),
    );
    expect(switchFinder, findsOneWidget,
        reason: '这一行必须画出开关，而不只是普通行');

    await tester.tap(find.text('启动时自动检查'));
    await tester.pumpAndSettle();
    expect(store.settings.autoCheckUpdate, isFalse,
        reason: '点击必须写回设置，否则启动检查无法关闭');

    // 反证：重新加载仍读到 false，下一次启动才会真的跳过检查。
    final reloaded = await AppStore.load();
    expect(reloaded.settings.autoCheckUpdate, isFalse);
  });
}
