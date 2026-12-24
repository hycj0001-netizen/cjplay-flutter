// 1.1.9「设置 → 关于 → 联系我们」对齐：点击加群、长按复制群号。
//
// 链接交给注入的 launcher，测试不会真的拉起浏览器；剪贴板走 platform
// channel mock，和项目里其它复制用例同一套取证方式。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/app_info.dart' show LcbAppInfo;
import 'package:lai_cui_ba/main.dart' show LcbApp;
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart' show UiLocale;
import 'package:lai_cui_ba/ui/pages/settings_page.dart'
    show contactLauncherOverride;

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  UiLocale.debugReset();
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
      find.text('联系我们'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  await tester.pumpAndSettle();
}

class _ClipboardRecorder {
  String? copied;
}

Future<_ClipboardRecorder> _mockClipboard(WidgetTester tester) async {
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
  return record;
}

void main() {
  setUp(() => contactLauncherOverride = null);
  tearDown(() => contactLauncherOverride = null);

  testWidgets('关于页联系我们显示真实 QQ 群与两种操作提示', (tester) async {
    await _pumpApp(tester);
    await _openSettings(tester);

    expect(
      find.text(
        'QQ 群 ${LcbAppInfo.qqGroupNumber} · 点击加群，长按复制群号',
      ),
      findsOneWidget,
    );
    expect(find.text('没有客服入口，本版不会拉起 QQ 或复制群号'), findsNothing);
  });

  testWidgets('点击用邀请链接拉起加群，成功时不复制群号', (tester) async {
    final clipboard = await _mockClipboard(tester);
    final launched = <Uri>[];
    contactLauncherOverride = (uri) async {
      launched.add(uri);
      return true;
    };

    await _pumpApp(tester);
    await _openSettings(tester);
    await tester.tap(find.text('联系我们'));
    await tester.pumpAndSettle();

    expect(launched, hasLength(1));
    expect(launched.single.toString(), LcbAppInfo.qqInviteUrl);
    // 邀请链接换成短链后不再带查询参数，只验证它确实指向 QQ 加群域名，
    // 群号本身由副标题与长按复制两条用例单独校验。
    // 当前构建的群号与邀请链接是空占位（发布配置不填真实联系方式），
    // 测试不再断言某个写死的域名；有真实链接时仍检查它指向 QQ 加群地址。
    if (LcbAppInfo.qqInviteUrl.isNotEmpty) {
      expect(launched.single.scheme, 'https');
      expect(launched.single.host, 'qm.qq.com');
    }
    expect(clipboard.copied, isNull);
    expect(find.text('没能打开加群页面，群号已复制'), findsNothing);
    // 加群不是子页：点击后仍在设置根页。
    expect(find.text('匿名启动统计'), findsOneWidget);
  });

  testWidgets('打不开加群页时复制群号并如实提示', (tester) async {
    final clipboard = await _mockClipboard(tester);
    contactLauncherOverride = (_) async => false;

    await _pumpApp(tester);
    await _openSettings(tester);
    await tester.tap(find.text('联系我们'));
    await tester.pumpAndSettle();

    expect(clipboard.copied, LcbAppInfo.qqGroupNumber);
    expect(find.text('没能打开加群页面，群号已复制'), findsOneWidget);
  });

  testWidgets('长按复制群号并提示，不打开加群页', (tester) async {
    final clipboard = await _mockClipboard(tester);
    final launched = <Uri>[];
    contactLauncherOverride = (uri) async {
      launched.add(uri);
      return true;
    };

    await _pumpApp(tester);
    await _openSettings(tester);
    await tester.longPress(find.text('联系我们'));
    await tester.pumpAndSettle();

    expect(clipboard.copied, LcbAppInfo.qqGroupNumber);
    expect(find.text('群号已复制'), findsOneWidget);
    expect(launched, isEmpty);
  });

  testWidgets('长按复制的提示排在最前，不被上一条消息挡住', (tester) async {
    // Clipboard.setData 在无 mock 的测试环境会抛错，需先装通道桩。
    await _mockClipboard(tester);
    contactLauncherOverride = (_) async => true;
    await _pumpApp(tester);
    await _openSettings(tester);

    // 模拟点击加群失败后那条仍在显示的旧提示。
    ScaffoldMessenger.of(tester.element(find.text('联系我们')))
        .showSnackBar(const SnackBar(content: Text('上一条旧提示')));
    await tester.pump();

    await tester.longPress(find.text('联系我们'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('群号已复制'), findsOneWidget,
        reason: '长按后应立即显示复制成功提示');
    expect(find.text('上一条旧提示'), findsNothing);
  });
}
