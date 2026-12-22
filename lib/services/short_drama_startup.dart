import 'short_drama_follow.dart';
import 'store.dart';

/// 启动时静默检查短剧更新一次。
///
/// 1.1.9 明文「每次启动后台检查，发现更新后『我的』显示红点，进入后自动
/// 已读」。这里只在冷启动发起一次 [ShortDramaChecker.checkAll]，不是常驻
/// 后台服务，也不申请通知/自启动权限，符合「在线观看为主」的取舍。
///
/// 检查用的 detailFetcher 就是 [AppStore.detailReal]：真实源，查不到或失败
/// 的那条保留原快照、不虚报更新。写回时不标已读，让导航红点提示用户。
/// 返回是否有更新，方便日志；异常全部吞掉，绝不让启动流程因源不可用失败。
Future<bool> checkShortDramaOnStartup(
  AppStore store, {
  int? nowMs,
}) async {
  final follows = store.shortDramaFollows;
  if (follows.isEmpty) return false;
  try {
    final checker = ShortDramaChecker(
      detailFetcher: (item) => store.detailReal(item),
    );
    final result = await checker.checkAll(
      follows,
      nowMs: nowMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    await store.replaceShortDramaFollows(result.entries);
    return result.updatedCount > 0;
  } on Object {
    // 冷启动网络/源尚未就绪时不阻断，下次启动或手动检查还能重试。
    return false;
  }
}
