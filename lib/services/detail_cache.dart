import '../models/models.dart';

/// 详情页剧集列表的进程内缓存，按「当前源 + 站点 + 影片 id」分开存。
///
/// 实测 TVBox/jar 卡片大多只带 id 和海报，进详情必须发一次 detailContent；
/// 退出再进又要付同样的 2.7–7s。这里把源真的答上来的详情留住，让同一会话内
/// 反复进出同一部片零等待。
///
/// 只缓存带 playLines 的成功结果：失败（null）和没解析出线路的空详情都不落
/// 盘，否则用户会一直卡在空态、连重试都拿不到新数据。
///
/// TTL 15 分钟是更新窗口：影视资源按天更新，15 分钟足够让当天新集在下次进入
/// 时刷新，又不会在会话内频繁重拉。手动刷新、重新检测、删改源会立即清掉对应
/// 条目。只存内存：详情页本来就要重新装配源配置，落盘收益有限却带来隔夜旧数据。
class DetailCache {
  DetailCache({this.ttl = const Duration(minutes: 15), DateTime Function()? now})
      : _now = now ?? DateTime.now;

  /// 缓存有效期。测试可注入更短的值，不必真的等 15 分钟。
  final Duration ttl;

  final DateTime Function() _now;
  final Map<String, _CachedDetail> _details = {};

  /// 详情补拉只从「当前源」取运行时，所以键里的源也用 currentSource，
  /// 切到别的源不会读串；站点与影片 id 区分同一源下的不同剧集。
  static String keyOf(String sourceId, String? siteKey, String vodId) =>
      '$sourceId|${siteKey ?? ''}|$vodId';

  /// 未命中、已过期、时钟回拨都返回 null，并把过期条目清掉。
  MediaItem? read(String key) {
    final cached = _details[key];
    if (cached == null) return null;
    final age = _now().difference(cached.savedAt);
    if (age < Duration.zero || age >= ttl) {
      _details.remove(key);
      return null;
    }
    return cached.item;
  }

  /// 只存源真的答上来的成功详情。调用方负责先确认 playLines 非空。
  void put(String key, MediaItem item) {
    _details[key] = _CachedDetail(item, _now());
  }

  /// 删源 / 重新检测 / 改配置后清掉该源的全部详情，避免读到过期线路。
  void drop(String sourceId) {
    _details.removeWhere((key, _) => key.startsWith('$sourceId|'));
  }

  int get length => _details.length;
}

class _CachedDetail {
  const _CachedDetail(this.item, this.savedAt);

  final MediaItem item;
  final DateTime savedAt;
}
