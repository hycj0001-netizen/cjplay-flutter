import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/models/models.dart';

void main() {
  test('默认布局与播放页现有顺序一致，覆盖全部真实按钮', () {
    const layout = PlayerButtonLayout.defaults;
    expect(layout.isDefault, isTrue);
    expect(layout.top, [
      'kernel',
      'decoder',
      'intro',
      'skip',
      'outro',
      'comments',
      'diagnose',
    ]);
    expect(layout.bottom, [
      'rate',
      'subtitle',
      'aspect',
      'picture',
      'info',
      'cast',
      'episodes',
      'mini',
      'volume',
      'fullscreen',
    ]);
    // 截图默认收在「不显示」里，音量位置可调。
    expect(layout.hidden, ['shot']);
    expect(
      {...layout.top, ...layout.bottom, ...layout.hidden}.length,
      PlayerButtonLayout.topIds.length +
          PlayerButtonLayout.bottomIds.length +
          PlayerButtonLayout.hiddenIds.length,
    );
  });

  test('旧版默认布局升级为新默认；自定义过的布局只补音量，保留截图位置', () {
    const legacyBottom = [
      'rate',
      'subtitle',
      'aspect',
      'picture',
      'info',
      'cast',
      'episodes',
      'mini',
      'shot',
      'fullscreen',
    ];
    final upgraded = PlayerButtonLayout.fromJson({
      'top': PlayerButtonLayout.topIds,
      'bottom': legacyBottom,
      'hidden': const [],
    });
    expect(upgraded.isDefault, isTrue);
    expect(upgraded.bottom, PlayerButtonLayout.bottomIds);
    expect(upgraded.hidden, ['shot']);

    // 动过顺序的旧配置不整体重置：音量插到全屏前，截图仍在用户放的位置。
    final custom = PlayerButtonLayout.fromJson({
      'top': PlayerButtonLayout.topIds,
      'bottom': const [
        'subtitle',
        'rate',
        'aspect',
        'picture',
        'info',
        'cast',
        'episodes',
        'mini',
        'shot',
        'fullscreen',
      ],
      'hidden': const [],
    });
    expect(custom.bottom, [
      'subtitle',
      'rate',
      'aspect',
      'picture',
      'info',
      'cast',
      'episodes',
      'mini',
      'shot',
      'volume',
      'fullscreen',
    ]);
    expect(custom.hidden, isEmpty);
  });

  test('重排与隐藏：组内移动、拖进不显示、再从隐藏拖回原栏位', () {
    const layout = PlayerButtonLayout.defaults;
    final reordered = layout.move('rate', group: 'bottom', targetId: 'subtitle', after: true);
    expect(reordered.bottom.take(3), ['subtitle', 'rate', 'aspect']);

    final hidden = reordered.move('comments', group: 'hidden');
    expect(hidden.hidden, ['shot', 'comments']);
    expect(hidden.top.contains('comments'), isFalse);

    final restored = hidden.move('comments', group: 'top', targetId: 'outro', after: false);
    expect(restored.hidden, ['shot']);
    expect(restored.top.indexOf('comments'), restored.top.indexOf('outro') - 1);

    // 音量控件可重排、可隐藏，也能从隐藏拖回底栏。
    expect(
      layout.move('volume', group: 'bottom', targetId: 'rate').bottom.first,
      'volume',
    );
    final hiddenVolume = layout.move('volume', group: 'hidden');
    expect(hiddenVolume.hidden, ['shot', 'volume']);
    expect(
      hiddenVolume
          .move('volume', group: 'bottom', targetId: 'fullscreen')
          .bottom
          .last,
      'fullscreen',
    );
  });

  test('非法移动被忽略：跨栏、未知按钮、目标不在目标组', () {
    const layout = PlayerButtonLayout.defaults;
    // 底栏按钮不能塞进顶栏，顶栏按钮也不能塞进底栏。
    expect(layout.move('rate', group: 'top').sameAs(layout), isTrue);
    expect(layout.move('kernel', group: 'bottom').sameAs(layout), isTrue);
    // 未知按钮或目标不属于该组时不写脏数据。
    expect(layout.move('nope', group: 'bottom').sameAs(layout), isTrue);
    expect(layout.move('rate', group: 'bottom', targetId: 'nope').sameAs(layout), isTrue);
  });

  test('脏数据归一：重复、未知、串栏、漏项与旧配置升级', () {
    final layout = PlayerButtonLayout.normalized(
      top: const ['comments', 'comments', 'rate', 'nope', 42, 'kernel'],
      bottom: const ['subtitle', 'subtitle'],
      hidden: const ['outro', 'kernel', 'ghost'],
    );
    // 串栏的 rate 不进顶栏，会补回底栏的默认位置。
    expect(layout.top.contains('rate'), isFalse);
    expect(layout.bottom, contains('rate'));
    expect(layout.top, [
      'comments',
      'kernel',
      'decoder',
      'intro',
      'skip',
      'diagnose',
    ]);
    // 隐藏区的 kernel 是重复项，不会把顶栏的 kernel 吞掉；漏掉的截图补进隐藏区。
    expect(layout.hidden, ['outro', 'shot']);
    expect(layout.bottom.take(2), ['rate', 'subtitle']);
    expect(layout.bottom.contains('subtitle'), isTrue);
  });

  test('漏项的新按钮补回默认分组，不会被旧配置吞掉', () {
    final layout = PlayerButtonLayout.normalized(
      top: const ['kernel'],
      bottom: const ['rate'],
      hidden: const [],
    );
    expect(layout.top, PlayerButtonLayout.topIds);
    expect(layout.bottom, PlayerButtonLayout.bottomIds);
    expect(layout.hidden, PlayerButtonLayout.hiddenIds);
  });

  test('toJson / fromJson 与 AppSettings 往返保持布局', () {
    final custom = PlayerButtonLayout.defaults
        .move('comments', group: 'hidden')
        .move('rate', group: 'bottom', targetId: 'subtitle', after: true);
    final json = custom.toJson();
    expect(PlayerButtonLayout.fromJson(json).sameAs(custom), isTrue);

    final settings = const AppSettings().copyWith(playerButtonLayout: custom);
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.playerButtonLayout.sameAs(custom), isTrue);

    // 写坏的字段退回默认布局，不影响其它设置加载。
    final broken = Map<String, dynamic>.from(settings.toJson())
      ..['playerButtonLayout'] = 'broken';
    expect(AppSettings.fromJson(broken).playerButtonLayout.isDefault, isTrue);
  });
}
