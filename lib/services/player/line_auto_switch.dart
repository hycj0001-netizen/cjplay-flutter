/// 「播放失败自动切换线路」的尝试表。
///
/// 同一个失败在 mpv 的 error stream 里会连报两句，而两条坏线路之间如果没有
/// 记忆就会来回跳、永远停在播放失败上。这里只记住**自动**试过哪些线路：
/// 用户自己点线路时调用 [reset]，下一轮又可以从第一条开始。
class LineAutoSwitch {
  LineAutoSwitch({Set<int>? tried}) : _tried = tried ?? <int>{};

  final Set<int> _tried;

  /// 已自动试过的线路下标，只读副本。
  Set<int> get tried => Set<int>.unmodifiable(_tried);

  int get triedCount => _tried.length;

  /// 当前线路确定打不开，记下它，避免下次又选回来。
  void markTried(int index) => _tried.add(index);

  void reset() => _tried.clear();

  /// [current] 连播放地址都没拿到（`playerContent` 返回了空 url）时，把它记成
  /// 死线并直接给出下一条可试的。和播放中失败的切换共用同一张表，自动换线
  /// 就不会在「解析失败」和「播放失败」之间来回跳回同一条坏线路。
  int? nextAfterFailure(int current, int lineCount) {
    markTried(current);
    return next(current, lineCount);
  }

  /// 从 [current] 往后找第一条还没自动试过的线路；全试完（或只有一条）返回
  /// null，让失败态老老实实留在屏幕上。
  int? next(int current, int lineCount) {
    if (lineCount < 2) return null;
    for (var offset = 1; offset < lineCount; offset++) {
      final candidate = (current + offset) % lineCount;
      if (!_tried.contains(candidate)) return candidate;
    }
    return null;
  }
}
