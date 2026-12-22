import 'short_drama_preload.dart';

/// 短剧预载的状态机：何时触发、失败后是否重试、给用户哪句提示。
///
/// 1.1.9 明文：
/// - 「（剩余）N 分钟时，检测并缓存下一集」——不是一开局就预载，而是临近结尾。
/// - 「下一集预载未完成」「下一集预载失败，稍后自动重试」
/// - 「下一集不是短剧」「文件超过预载缓存单集上限」「正在预载」
///
/// 纯逻辑、不碰计时器与网络，便于把触发边界和文案完全测死。计时与下载由
/// shell 驱动，本类只回答「现在该不该做」「这次结果算什么状态」「显示哪句」。
class ShortDramaPreloadCoordinator {
  ShortDramaPreloadCoordinator({this.retryLimit = 2});

  /// 下载失败后最多重试几次。0 表示不重试。
  final int retryLimit;

  /// 状态：idle / preloading / done / failed。
  String _state = 'idle';
  int _attempts = 0;
  String _notice = '';

  String get state => _state;
  int get attempts => _attempts;
  String get notice => _notice;

  /// 这一集是否已经触发过。用于避免进度回调反复触发同一次预载。
  bool get triggered => _state != 'idle';

  void reset() {
    _state = 'idle';
    _attempts = 0;
    _notice = '';
  }

  /// 本集是否短到值得预载下一集，且现在可以开始。
  ///
  /// [currentDuration] 是本集总时长（mpv 一报出来就知道）。原版触发点是
  /// 「剩余 N 分钟时」；短剧整集都短于 N 分钟，所以从开局起就满足，shell
  /// 用 `duration - N` 算出延迟。长剧（总时长 > N）本就不是短剧，不该预载。
  /// 提前量为 0 视为关掉；已触发过（含失败在重试）也不重复。
  bool shouldTrigger({
    required bool enabled,
    required bool nextIsDirectVideo,
    required bool alreadyCached,
    required Duration currentDuration,
    required int aheadMinutes,
  }) {
    if (!enabled || triggered || alreadyCached || !nextIsDirectVideo) {
      return false;
    }
    if (aheadMinutes <= 0 || currentDuration <= Duration.zero) return false;
    return currentDuration <= Duration(minutes: aheadMinutes);
  }

  /// 标记开始下载。返回是否允许（已被触发过则拒绝，防止重试与首次并发）。
  bool markStarted() {
    if (_state == 'preloading') return false;
    _state = 'preloading';
    _attempts++;
    _notice = '正在预载';
    return true;
  }

  /// 一次下载结果。返回 true 表示还应继续重试（调用方安排延迟）。
  bool markOutcome(PreloadOutcome outcome) {
    switch (outcome) {
      case PreloadOutcome.success:
      case PreloadOutcome.alreadyCached:
        // 已经缓存好（并发/重试撞车）也算完成，不提示、不重试。
        _state = 'done';
        _notice = '';
        return false;
      case PreloadOutcome.notDirectVideo:
        // 下一集不是短剧（m3u8 / 非直链），不是失败，别去重试。
        _state = 'done';
        _notice = '下一集不是短剧';
        return false;
      case PreloadOutcome.tooLarge:
        _state = 'done';
        _notice = '文件超过预载缓存单集上限';
        return false;
      case PreloadOutcome.failed:
        _state = 'failed';
        if (_attempts <= retryLimit) {
          _notice = '下一集预载失败，稍后自动重试';
          return true;
        }
        _notice = '下一集预载未完成';
        return false;
    }
  }

  /// 换集/退出时未完成就如实说明，不给「成功」的错觉。
  String noticeOnClose() =>
      _state == 'preloading' || _state == 'failed' ? '下一集预载未完成' : '';
}
