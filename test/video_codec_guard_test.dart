import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/services/store.dart';
import 'package:lai_cui_ba/services/video_codec_guard.dart';

void main() {
  group('VideoCodecGuard 档位', () {
    test('未命中兼容记录时沿用全局设置', () {
      expect(
        VideoCodecGuard.effectiveMode('hardware', compat: false),
        'hardware',
      );
      expect(
        VideoCodecGuard.effectiveMode('software', compat: false),
        'software',
      );
      expect(VideoCodecGuard.hwdecFor('hardware'), 'auto-safe');
      expect(VideoCodecGuard.hwdecFor('software'), 'no');
    });

    test('命中兼容记录退为拷贝式硬解，但用户选软解时软解优先', () {
      expect(VideoCodecGuard.effectiveMode('hardware', compat: true), 'copy');
      expect(VideoCodecGuard.hwdecFor('copy'), 'auto-copy');
      expect(
        VideoCodecGuard.effectiveMode('software', compat: true),
        'software',
      );
    });
  });

  group('兼容名单', () {
    test('同一视频再次异常只更新不堆叠，清一条只放一条', () {
      const first = CodecCompatEntry(key: 'a|ep1', label: 'A 第1集', at: 1);
      const second = CodecCompatEntry(key: 'b|ep2', label: 'B 第2集', at: 2);
      final marked = VideoCodecGuard.markAbnormal(
        const [first, second],
        key: 'a|ep1',
        label: 'A 第1集',
        at: 9,
      );
      expect(marked.length, 2);
      expect(marked.first.key, 'a|ep1');
      expect(marked.first.at, 9);
      expect(marked.last.key, 'b|ep2');

      expect(
        VideoCodecGuard.clear(marked, key: 'a|ep1').single.key,
        'b|ep2',
      );
      expect(VideoCodecGuard.clear(marked), isEmpty);
    });
  });

  group('active 标记落盘', () {
    test('正常退出清标记，重载后不降级', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.beginPlayback('s|ep1', '测试 第1集');
      expect(store.isCodecCompat('s|ep1'), isFalse);

      await store.endPlayback('s|ep1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('playbackActive'), isNull);

      final reloaded = await AppStore.load();
      expect(reloaded.isCodecCompat('s|ep1'), isFalse);
    });

    test('标记活到下次启动就把该视频记为兼容，且只记一次', () async {
      SharedPreferences.setMockInitialValues({
        'playbackActive': jsonEncode({
          'key': 's|ep1',
          'label': '测试 第1集',
          'at': 123456,
        }),
      });
      final store = await AppStore.load();
      expect(store.isCodecCompat('s|ep1'), isTrue);
      expect(store.codecCompatEntries.single.label, '测试 第1集');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('playbackActive'), isNull);

      final reloaded = await AppStore.load();
      expect(reloaded.codecCompatEntries.length, 1);
      expect(reloaded.isCodecCompat('s|ep1'), isTrue);
    });

    test('降级提示只在异常恢复那次给一次，兼容名单仍持久', () async {
      SharedPreferences.setMockInitialValues({
        'playbackActive': jsonEncode({
          'key': 's|ep1',
          'label': '测试 第1集',
          'at': 123456,
        }),
      });
      final recovered = await AppStore.load();
      // 解码降级仍在，但提示是一次性的：消费后同一进程再开不再弹。
      expect(recovered.isCodecCompat('s|ep1'), isTrue);
      expect(recovered.consumeCodecNotice('s|ep1'), isTrue);
      expect(recovered.consumeCodecNotice('s|ep1'), isFalse);
      expect(recovered.consumeCodecNotice('s|ep2'), isFalse);

      // 下一次启动已从兼容名单恢复，但本次没有异常退出，不该再有提示。
      final normal = await AppStore.load();
      expect(normal.isCodecCompat('s|ep1'), isTrue);
      expect(normal.consumeCodecNotice('s|ep1'), isFalse);
    });

    test('清除记录后下次启动不再降级', () async {
      SharedPreferences.setMockInitialValues({
        'codecCompatVideos': jsonEncode([
          {'key': 's|ep1', 'label': '测试 第1集', 'at': 1},
        ]),
      });
      final store = await AppStore.load();
      expect(store.isCodecCompat('s|ep1'), isTrue);

      await store.clearCodecCompat('s|ep1');
      expect(store.isCodecCompat('s|ep1'), isFalse);

      final reloaded = await AppStore.load();
      expect(reloaded.isCodecCompat('s|ep1'), isFalse);
    });

    test('旧页退出不会清掉新页刚写的标记', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.beginPlayback('s|ep1', '测试 第1集');
      await store.beginPlayback('s|ep2', '测试 第2集');
      await store.endPlayback('s|ep1');

      final reloaded = await AppStore.load();
      expect(reloaded.isCodecCompat('s|ep1'), isFalse);
      expect(reloaded.isCodecCompat('s|ep2'), isTrue);
    });
  });
}
