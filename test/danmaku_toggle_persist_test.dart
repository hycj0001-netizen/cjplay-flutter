import 'package:flutter_test/flutter_test.dart';

import 'package:lai_cui_ba/services/danmaku/danmaku_api.dart'
    show DanmakuSource;
import 'package:lai_cui_ba/ui/pages/player_page.dart'
    show
        danmakuToggleOutcome,
        DanmakuToggleOutcome,
        DanmakuToggleOutcomeX;

/// 底栏弹幕开关必须把结果写回 AppSettings.danmakuEnabled，否则下次进播放页
/// 又从 store 读回旧值重新高亮。这里只测切换的决策（凭据拦截 / 是否写回），
/// 不碰 mpv——真正的播放器在测试环境起不来。
void main() {
  test('无凭据的内置源：关→写回 false，开被拦截且不写回', () {
    const sources = [DanmakuSource.builtin];

    // 关掉时一定写回，这样下次进播放页不再高亮。
    final off = danmakuToggleOutcome(current: true, sources: sources);
    expect(off, DanmakuToggleOutcome.turnOff);
    expect(off.shouldPersist, isTrue);
    expect(off.persistedValue, isFalse);

    // 没有凭据时想开：拦住，既不改本地也不写回。
    final blocked = danmakuToggleOutcome(current: false, sources: sources);
    expect(blocked, DanmakuToggleOutcome.blocked);
    expect(blocked.shouldPersist, isFalse);
  });

  test('有凭据 / 自建源：开→写回 true，关→写回 false', () {
    const withKey = [
      DanmakuSource(id: 'dandanplay', name: '弹弹play', appId: 'a', appSecret: 'b'),
    ];
    const selfHosted = [
      DanmakuSource(id: 'self', name: '自建', baseUrl: 'https://dm.example.com'),
    ];

    for (final sources in [withKey, selfHosted]) {
      final on = danmakuToggleOutcome(current: false, sources: sources);
      expect(on, DanmakuToggleOutcome.turnOn);
      expect(on.shouldPersist, isTrue);
      expect(on.persistedValue, isTrue);

      final off = danmakuToggleOutcome(current: true, sources: sources);
      expect(off, DanmakuToggleOutcome.turnOff);
      expect(off.persistedValue, isFalse);
    }
  });
}
