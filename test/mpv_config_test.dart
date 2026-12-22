import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/player/mpv_config.dart';

void main() {
  group('MpvConfig.parse', () {
    test('按 1.1.9 原文解析：一行一个 key=value，# 注释与空行跳过', () {
      final parsed = MpvConfig.parse('''
# 自定义 mpv.conf
hwdec=mediacodec-copy
video-sync=display-resample

  # 缩进注释也算注释
''');
      expect(parsed, {
        'hwdec': 'mediacodec-copy',
        'video-sync': 'display-resample',
      });
    });

    test('同名 key 后写覆盖先写，和 mpv.conf 一致', () {
      final parsed = MpvConfig.parse('hwdec=no\nhwdec=auto-safe');
      expect(parsed, {'hwdec': 'auto-safe'});
    });

    test('坏行跳过：缺 =、空 key、带空格的 key 都不进属性表', () {
      final parsed = MpvConfig.parse('''
no-equal-sign
=value
bad key=1
hwdec = auto-safe
''');
      expect(parsed, {'hwdec': 'auto-safe'});
    });

    test('值原样保留（数字也是字符串），空白被裁掉', () {
      final parsed = MpvConfig.parse('volume= 80 \ncache-secs= 5 ');
      expect(parsed, {'volume': '80', 'cache-secs': '5'});
    });

    test('空文本不产生任何属性', () {
      expect(MpvConfig.parse(''), isEmpty);
      expect(MpvConfig.parse('  \n# only comment\n'), isEmpty);
    });

    test('输出目标属性被挡，画面不会被踢出 Flutter Texture', () {
      // media_kit 靠 vo=libmpv 画进 Texture；自定义配置在其后应用，写 vo=gpu
      // 会让 libmpv 自开原生窗口（package:media_kit）。属性名大小写不敏感。
      final parsed = MpvConfig.parse('''
vo=gpu
VO=gpu-next
gpu-api=vulkan
GPU-Context=win32
hwdec=mediacodec-copy
''');
      expect(parsed, {'hwdec': 'mediacodec-copy'});
      for (final key in MpvConfig.blockedKeys) {
        expect(parsed.containsKey(key), isFalse);
      }
    });
  });

  group('AppSettings.mpvConfig', () {
    test('随设置往返持久化，缺省为空串', () {
      const raw = 'hwdec=no\nvideo-sync=display-resample';
      const settings = AppSettings(mpvConfig: raw);
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.mpvConfig, raw);
      expect(AppSettings.fromJson({}).mpvConfig, '');
    });

    test('copyWith 能清空自定义配置', () {
      const settings = AppSettings(mpvConfig: 'hwdec=no');
      expect(settings.copyWith(mpvConfig: '').mpvConfig, '');
      expect(settings.copyWith().mpvConfig, 'hwdec=no');
    });
  });
}
