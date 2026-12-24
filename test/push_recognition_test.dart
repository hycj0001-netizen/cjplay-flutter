import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/ui/widgets/push_recognition.dart';

void main() {
  Future<AppStore> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1344, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    await tester.pumpWidget(LcbApp(store: store));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    // 设置根页顶部新增内容/播放与显示分组后，「推送识别」落到懒加载视口外，
    // 未构建的行 ensureVisible 找不到，必须先滚动把它带进视口。
    await tester.scrollUntilVisible(
      find.text('推送识别'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('推送识别'));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('推送识别页按 1.1.9 摆两按钮两组与资源选择弹框', (tester) async {
    final store = await pumpPage(tester);

    expect(find.text('粘贴视频地址、网盘分享、磁力链接...'), findsOneWidget);
    expect(find.text('读取剪贴板'), findsOneWidget);
    expect(find.text('识别并打开'), findsOneWidget);
    expect(find.text('推送解析用的资源'), findsOneWidget);
    expect(find.text('自动'), findsOneWidget);
    expect(find.text('自动识别剪贴板'), findsOneWidget);

    await tester.tap(find.text('推送解析用的资源'));
    await tester.pumpAndSettle();
    expect(find.text('推送解析用哪个资源'), findsOneWidget);
    expect(find.text('自动（当前资源优先）'), findsOneWidget);
    expect(find.text('手动指定'), findsOneWidget);
    await tester.tap(find.text('手动指定'));
    await tester.pumpAndSettle();
    expect(store.settings.extra[pushResourceKey], 'manual');
  });

  testWidgets('空链接给诚实提示，不伪造解析结果', (tester) async {
    await pumpPage(tester);

    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.text = '这是一段普通文本';
    await tester.tap(find.text('识别并打开'));
    await tester.pumpAndSettle();
    expect(find.textContaining('网盘分享解析尚未接入'), findsOneWidget);
  });

  testWidgets('自动识别开关保存真实偏好，不声称已接入后台监听', (tester) async {
    final store = await pumpPage(tester);

    await tester.tap(find.text('自动识别剪贴板'));
    await tester.pumpAndSettle();
    expect(store.settings.extra[pushAutoClipboardKey], isTrue);
    expect(find.textContaining('剪贴板自动识别尚未接入'), findsOneWidget);
  });
}
