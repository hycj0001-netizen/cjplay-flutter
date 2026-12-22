// 1.1.9「设置 → AI 大模型」页对齐验证。
//
// 重点：五个子项都是弹框不是子页面；真配置项写回 AppSettings；
// 未接入项保留原版设置项、真存偏好但给诚实说明，不伪造已生效。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/core/store_scope.dart';
import 'package:lai_cui_ba/main.dart';
import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/ui_locale.dart';
import 'package:lai_cui_ba/ui/widgets/ai_model_settings.dart';
import 'package:lai_cui_ba/ui/widgets/choice_dialog.dart'
    show LcbChoiceDialog;

Future<AppStore> _pumpApp(WidgetTester tester, {double height = 2600}) async {
  UiLocale.debugReset();
  tester.view.physicalSize = Size(1920, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  await tester.pumpWidget(LcbApp(store: store));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.tap(find.text('设置').first);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('AI 大模型'));
  await tester.tap(find.text('AI 大模型'));
  await tester.pumpAndSettle();
  return store;
}

/// 弹框选项在 LcbChoiceDialog 内，底层设置行的文字同名，
/// 一律用弹框选项组的固定 key 定位；find.byType 会被泛型擦除成 dynamic 匹配不到。
Finder _option(String label) => find.descendant(
      of: find.byKey(LcbChoiceDialog.optionsKey),
      matching: find.text(label),
    );

AppStore _store(WidgetTester tester) =>
    tester.widget<StoreScope>(find.byType(StoreScope)).notifier!;

void main() {
  testWidgets('服务商是选择服务商弹框，11 项逐字对齐，选中写回偏好', (tester) async {
    await _pumpApp(tester);

    await tester.ensureVisible(find.text('OpenAI'));
    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();
    expect(find.text('选择服务商'), findsOneWidget);
    for (final provider in aiProviders) {
      expect(_option(provider), findsOneWidget);
    }

    await tester.tap(_option('DeepSeek'));
    await tester.pumpAndSettle();
    expect(find.text('选择服务商'), findsNothing);
    expect(_store(tester).settings.extra[aiProviderKey], 'DeepSeek');
  });

  testWidgets('显示方式弹框两选项，切到只要集数写真字段', (tester) async {
    final store = await _pumpApp(tester);
    expect(store.settings.titleCleanOnlyNumber, isFalse);

    await tester.ensureVisible(find.text('完整显示剧名'));
    await tester.tap(find.text('完整显示剧名'));
    await tester.pumpAndSettle();
    expect(find.text('集名显示方式'), findsOneWidget);
    expect(_option(aiDisplayFullValue), findsOneWidget);
    expect(_option(aiDisplayOnlyNumber), findsOneWidget);

    await tester.tap(_option(aiDisplayOnlyNumber));
    await tester.pumpAndSettle();
    expect(_store(tester).settings.titleCleanOnlyNumber, isTrue);
  });

  testWidgets('原文语言弹框 13 项含自动识别，翻译成弹框 13 项含 Tiếng Việt',
      (tester) async {
    await _pumpApp(tester);

    await tester.ensureVisible(find.text('自动识别'));
    await tester.tap(find.text('自动识别'));
    await tester.pumpAndSettle();
    // 标题在底层行和弹框各一次，用选项组 key 确认弹框打开。
    expect(find.byKey(LcbChoiceDialog.optionsKey), findsOneWidget);
    for (final lang in aiSourceLanguages) {
      expect(_option(lang), findsOneWidget);
    }
    await tester.tap(_option('日本語'));
    await tester.pumpAndSettle();
    expect(_store(tester).settings.extra[aiSourceLangKey], '日本語');

    // 底层「翻译成」行的值，不是弹框里的同名项。
    await tester.tap(find.text('简体中文').first);
    await tester.pumpAndSettle();
    expect(find.byKey(LcbChoiceDialog.optionsKey), findsOneWidget);
    for (final lang in aiTargetLanguages) {
      expect(_option(lang), findsOneWidget);
    }
    await tester.tap(_option('Tiếng Việt'));
    await tester.pumpAndSettle();
    expect(_store(tester).settings.aiTargetLang, 'Tiếng Việt');
  });

  testWidgets('选模型是弹框不是子页面，底部诚实说明模型列表未接入', (tester) async {
    await _pumpApp(tester);

    await tester.ensureVisible(find.text('选模型'));
    await tester.tap(find.text('选模型'));
    await tester.pumpAndSettle();
    expect(find.text('选择模型'), findsOneWidget);
    expect(find.text('服务商没有返回模型列表，请手动填写'), findsOneWidget);
    expect(_option('gpt-4o-mini'), findsOneWidget);
  });

  testWidgets('保存写真配置：三个输入框写回 store', (tester) async {
    final store = await _pumpApp(tester);
    expect(store.settings.aiApiKey, isEmpty);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'https://example.com/v1');
    await tester.enterText(fields.at(1), 'sk-local-test');
    await tester.enterText(fields.at(2), 'my-model');
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final after = _store(tester);
    expect(after.settings.aiBaseUrl, 'https://example.com/v1');
    expect(after.settings.aiApiKey, 'sk-local-test');
    expect(after.settings.aiModel, 'my-model');
  });

  testWidgets('保留资源大小：保留设置项、存偏好、提示未接入', (tester) async {
    await _pumpApp(tester);
    await tester.ensureVisible(find.text('保留资源大小'));
    await tester.tap(find.text('保留资源大小'));
    await tester.pumpAndSettle();
    expect(find.textContaining('尚未接入'), findsOneWidget);
    expect(_store(tester).settings.extra[aiKeepSizeKey], isFalse);
  });

  testWidgets('双语显示：保留设置项、存偏好、提示未接入', (tester) async {
    await _pumpApp(tester);
    await tester.ensureVisible(find.text('双语显示'));
    await tester.tap(find.text('双语显示'));
    await tester.pumpAndSettle();
    expect(find.textContaining('双语显示已'), findsOneWidget);
    expect(_store(tester).settings.extra[aiBilingualKey], isFalse);
  });

  testWidgets('Py 源安全检测：保留设置项、存偏好、不伪造已检测', (tester) async {
    await _pumpApp(tester);
    await tester.ensureVisible(find.text('检测 Py 源安全性'));
    await tester.tap(find.text('检测 Py 源安全性'));
    await tester.pumpAndSettle();
    expect(find.textContaining('不会真的分析源码'), findsOneWidget);
    expect(_store(tester).settings.extra[aiPySafetyKey], isTrue);
  });

  testWidgets('集名净化三开关写真字段，清缓存给真实提示', (tester) async {
    final store = await _pumpApp(tester);
    expect(store.settings.titleCleanEnabled, isFalse);
    expect(store.settings.titleCleanDetail, isTrue);
    expect(store.settings.titleCleanSearch, isTrue);

    await tester.ensureVisible(find.text('集名乱序自动整理'));
    await tester.tap(find.text('集名乱序自动整理'));
    await tester.pumpAndSettle();
    expect(_store(tester).settings.titleCleanEnabled, isTrue);

    await tester.ensureVisible(find.text('清除 AI 整理缓存'));
    await tester.tap(find.text('清除 AI 整理缓存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('下次打开会重新整理'), findsOneWidget);
  });

  testWidgets('分组标题与卡片之间留足纵向间距，不粘连', (tester) async {
    await _pumpApp(tester);

    // 找到「集名与标题净化」标题（非第一个分组），它必须有 26px 上间距。
    final label = find.text('集名与标题净化').first;
    final padding = tester.widget<Padding>(
      find.ancestor(of: label, matching: find.byType(Padding)).first,
    );
    expect(padding.padding, const EdgeInsets.fromLTRB(10, 26, 0, 13));

    // 第一个分组「大模型」顶部不留间距。
    final firstLabel = find.text('大模型').first;
    final firstPadding = tester.widget<Padding>(
      find.ancestor(of: firstLabel, matching: find.byType(Padding)).first,
    );
    expect(firstPadding.padding, const EdgeInsets.fromLTRB(10, 0, 0, 13));
  });

  testWidgets('字幕翻译说明与清除缓存卡片之间留间距，不粘连', (tester) async {
    await _pumpApp(tester);
    // 这段说明后面直接跟卡片，bottomGap 必须是 14 而不是默认 4。
    final note = find.text(aiBilingualNote);
    final padding = tester.widget<Padding>(
      find.ancestor(of: note, matching: find.byType(Padding)).first,
    );
    expect(padding.padding, const EdgeInsets.fromLTRB(10, 8, 10, 14));
  });
}
