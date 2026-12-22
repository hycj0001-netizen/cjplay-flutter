import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';

/// 「播完自动下一集」是一个默认开的开关，只有一条规则值得钉住：老备份里没
/// 有这个键时要读成「开」，否则升级上来的用户会静默丢掉这个功能。
void main() {
  group('autoNextEpisode', () {
    test('默认是开的', () {
      expect(const AppSettings().autoNextEpisode, isTrue);
    });

    test('旧备份里没有这个键时读成开', () {
      // 0.5.4 及以前的 settings.json 里根本不存在这个字段。
      final s = AppSettings.fromJson(const <String, Object?>{'themeMode': 'dark'});
      expect(s.autoNextEpisode, isTrue);
      expect(s.themeMode, 'dark');
    });

    test('关掉之后能原样存回去', () {
      final off = const AppSettings().copyWith(autoNextEpisode: false);
      expect(off.autoNextEpisode, isFalse);

      final back = AppSettings.fromJson(off.toJson());
      expect(back.autoNextEpisode, isFalse);
    });

    test('copyWith 不碰其他字段', () {
      const base = AppSettings();
      final off = base.copyWith(autoNextEpisode: false);
      expect(off.skipIntroOutro, base.skipIntroOutro);
      expect(off.shortDramaPreload, base.shortDramaPreload);
      expect(off.playerVolume, base.playerVolume);
    });
  });
}
