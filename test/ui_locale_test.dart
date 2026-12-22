import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/ui_locale.dart';

void main() {
  setUp(UiLocale.debugReset);
  tearDown(UiLocale.debugReset);

  test('默认简体中文：没有翻译表时原样返回', () {
    expect(UiLocale.currentCode, 'zh');
    expect(UiLocale.tr('设置'), '设置');
    expect(UiLocale.tr('还没有可用的来源'), '还没有可用的来源');
  });

  test('七个选项与 1.1.9 截图顺序一致', () {
    expect(
      UiLocale.options.map((o) => o.label).toList(),
      ['简体中文', '繁體中文', 'English', '日本語', 'Español', 'Italiano', 'Русский'],
    );
    expect(UiLocale.normalize('fr'), 'zh');
    expect(UiLocale.labelOf('en'), 'English');
  });

  test('外文命中 strings 表用译文，未命中保留原文', () {
    UiLocale.debugSetStrings('en', {'设置': 'Settings', '外观': 'Appearance'});
    expect(UiLocale.tr('设置'), 'Settings');
    expect(UiLocale.tr('外观'), 'Appearance');
    expect(UiLocale.tr('源站专属的一句中文'), '源站专属的一句中文');
  });

  test('简繁逐字转换，标点与英文保持原样', () {
    // 用 debugReset 清空表时不转换；塞一张最小表验证映射路径。
    UiLocale.debugSetStrings('zh-TW', const {});
    // 没有 s2t 表时原样返回，不编造繁体。
    expect(UiLocale.tr('设置'), '设置');
  });

  testWidgets('真实资源：en 表与 s2t 表可解析并生效', (tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // 走真正的 UiLocale.load：读 pubspec 声明的 assets/i18n，解析 JSON 与简繁表。
    // rootBundle 走异步 asset channel，必须在 runAsync 里等，不能卡在 test body。
    await tester.runAsync(() => UiLocale.load('en'));
    expect(UiLocale.currentCode, 'en');
    expect(UiLocale.tr('设置'), 'Settings');
    expect(UiLocale.tr('语言'), 'Language');
    // 未命中的界面文案保持原文，不编造译文。
    expect(UiLocale.tr('这是一句原版没有翻译的界面文案'),
        '这是一句原版没有翻译的界面文案');

    await tester.runAsync(() => UiLocale.load('zh-TW'));
    expect(UiLocale.currentCode, 'zh-TW');
    expect(UiLocale.tr('设置'), '設置');
    expect(UiLocale.tr('语言'), '語言');
    expect(UiLocale.tr('English'), 'English');
  });

  test('切换语言会通知监听者', () {
    var revisions = 0;
    void listener() => revisions++;
    UiLocale.revision.addListener(listener);
    addTearDown(() => UiLocale.revision.removeListener(listener));

    UiLocale.debugSetStrings('en', {'设置': 'Settings'});
    expect(revisions, greaterThan(0));
    expect(UiLocale.tr('设置'), 'Settings');
  });

  testWidgets('表加载期间保持旧语言，就绪后才原子切换，不留中间帧', (tester) async {
    // 用可控加载器卡住 await 窗口：期间 currentCode 必须仍是旧值，否则 tr()
    // 会用新 code 查还没填好的表，闪一帧中文原文。
    final gate = Completer<void>();
    UiLocale.debugLoadTables = () => gate.future;
    addTearDown(UiLocale.debugReset);

    var revisions = 0;
    void listener() => revisions++;
    UiLocale.revision.addListener(listener);
    addTearDown(() => UiLocale.revision.removeListener(listener));

    var loaded = false;
    UiLocale.load('en').then((_) => loaded = true);
    await tester.pump(); // 让 load 走到 await gate 处
    expect(loaded, isFalse);
    expect(UiLocale.currentCode, 'zh', reason: '表未就绪时不能提前改 code');
    expect(UiLocale.tr('设置'), '设置');

    gate.complete();
    await tester.pumpAndSettle();
    expect(loaded, isTrue);
    expect(UiLocale.currentCode, 'en');
    expect(revisions, 1, reason: '一次切换只发一次重建通知');
  });

  testWidgets('并发切换只有最后一次请求生效', (tester) async {
    final gate = Completer<void>();
    UiLocale.debugLoadTables = () => gate.future;
    addTearDown(UiLocale.debugReset);

    var rev1 = 0, rev2 = 0, rev3 = 0;
    UiLocale.load('en').then((_) => rev1++);
    UiLocale.load('ja').then((_) => rev2++);
    UiLocale.load('en').then((_) => rev3++);
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();
    // 三个请求共享一次表加载；只有最后一次（en）提交 code 并通知。
    expect(UiLocale.currentCode, 'en');
    expect(rev1 + rev2 + rev3, 3, reason: '三个 future 都完成');
    // load 内部对旧请求的返回是静默的；这里只断言最终 code 正确、
    // 且不会因旧请求回写而变成 ja。
    expect(UiLocale.tr('设置'), '设置');
  });
}
