import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/short_drama_preload.dart';
import 'package:lai_cui_ba/services/short_drama_preload_coordinator.dart';

bool _eligible({
  required Duration currentDuration,
  int aheadMinutes = 5,
  bool enabled = true,
  bool nextIsDirectVideo = true,
  bool alreadyCached = false,
}) =>
    ShortDramaPreloadCoordinator().shouldTrigger(
      enabled: enabled,
      nextIsDirectVideo: nextIsDirectVideo,
      alreadyCached: alreadyCached,
      currentDuration: currentDuration,
      aheadMinutes: aheadMinutes,
    );

void main() {
  group('触发窗口', () {
    test('本集短于窗口才触发，长剧/已缓存/非直链都不触发', () {
      expect(_eligible(currentDuration: const Duration(minutes: 5)), isTrue);
      expect(_eligible(currentDuration: const Duration(minutes: 4, seconds: 30)), isTrue);
      expect(_eligible(currentDuration: const Duration(minutes: 5, seconds: 1)), isFalse);
      expect(_eligible(currentDuration: Duration.zero), isFalse);
      expect(_eligible(currentDuration: const Duration(minutes: 2), enabled: false), isFalse);
      expect(
        _eligible(currentDuration: const Duration(minutes: 2), nextIsDirectVideo: false),
        isFalse,
      );
      expect(
        _eligible(currentDuration: const Duration(minutes: 2), alreadyCached: true),
        isFalse,
      );
    });

    test('提前量为 0 视为关掉触发', () {
      expect(_eligible(currentDuration: const Duration(minutes: 2), aheadMinutes: 0), isFalse);
    });

    test('同一集触发过就不再重复', () {
      final coord = ShortDramaPreloadCoordinator();
      expect(
        coord.shouldTrigger(
          enabled: true,
          nextIsDirectVideo: true,
          alreadyCached: false,
          currentDuration: const Duration(minutes: 2),
          aheadMinutes: 5,
        ),
        isTrue,
      );
      coord.markStarted();
      expect(
        coord.shouldTrigger(
          enabled: true,
          nextIsDirectVideo: true,
          alreadyCached: false,
          currentDuration: const Duration(minutes: 1),
          aheadMinutes: 5,
        ),
        isFalse,
      );
    });
  });

  group('状态与文案', () {
    test('开始后显示正在预载，成功静默完成', () {
      final coord = ShortDramaPreloadCoordinator();
      expect(coord.markStarted(), isTrue);
      expect(coord.state, 'preloading');
      expect(coord.notice, '正在预载');
      expect(coord.markOutcome(PreloadOutcome.success), isFalse);
      expect(coord.state, 'done');
      expect(coord.notice, isEmpty);
      expect(coord.markStarted(), isTrue); // done 之后可以重新开始（重试）
    });

    test('不是短剧 / 超上限按说明提示，不重试', () {
      final coord = ShortDramaPreloadCoordinator()
        ..markStarted()
        ..markOutcome(PreloadOutcome.notDirectVideo);
      expect(coord.notice, '下一集不是短剧');
      expect(coord.state, 'done');

      final big = ShortDramaPreloadCoordinator()
        ..markStarted()
        ..markOutcome(PreloadOutcome.tooLarge);
      expect(big.notice, '文件超过预载缓存单集上限');
      expect(big.state, 'done');
    });

    test('失败先提示稍后重试，超过次数后报未完成', () {
      final coord = ShortDramaPreloadCoordinator(retryLimit: 2);
      coord.markStarted(); // 第 1 次
      expect(coord.markOutcome(PreloadOutcome.failed), isTrue);
      expect(coord.notice, '下一集预载失败，稍后自动重试');

      coord.markStarted(); // 第 2 次
      expect(coord.markOutcome(PreloadOutcome.failed), isTrue);

      coord.markStarted(); // 第 3 次
      expect(coord.markOutcome(PreloadOutcome.failed), isFalse);
      expect(coord.notice, '下一集预载未完成');
    });

    test('已缓存视作完成，不提示不重试', () {
      final coord = ShortDramaPreloadCoordinator()
        ..markStarted()
        ..markOutcome(PreloadOutcome.alreadyCached);
      expect(coord.state, 'done');
      expect(coord.notice, isEmpty);
    });

    test('退出时未完成如实提示，成功/空闲不提示', () {
      final pending = ShortDramaPreloadCoordinator()..markStarted();
      expect(pending.noticeOnClose(), '下一集预载未完成');

      final failed = ShortDramaPreloadCoordinator(retryLimit: 0)
        ..markStarted()
        ..markOutcome(PreloadOutcome.failed);
      expect(failed.noticeOnClose(), '下一集预载未完成');

      final done = ShortDramaPreloadCoordinator()
        ..markStarted()
        ..markOutcome(PreloadOutcome.success);
      expect(done.noticeOnClose(), isEmpty);
      expect(ShortDramaPreloadCoordinator().noticeOnClose(), isEmpty);
    });

    test('reset 清空状态与重试次数', () {
      final coord = ShortDramaPreloadCoordinator(retryLimit: 2)
        ..markStarted()
        ..markOutcome(PreloadOutcome.failed);
      expect(coord.attempts, 1);
      coord.reset();
      expect(coord.state, 'idle');
      expect(coord.attempts, 0);
      expect(coord.triggered, isFalse);
      expect(coord.notice, isEmpty);
    });
  });
}
