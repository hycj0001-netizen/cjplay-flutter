import '../models/models.dart';

/// A short-drama follow recorded from a real playable source.
///
/// 1.1.9 明文：「在作品详情页点『追更』，选择『短剧』。支持整季上新与逐集更新。」
/// 「从原资源跟踪季数与集数；开通云预约后也会查询短剧之家目录。」
///
/// 基础模式完全在Local：加入时把作品当时的资源标识（站点 + 资源 id）连同
/// 季数与集数快照记下来；检查时用该资源重新拉详情，比较新的季/集是否超过
/// 快照。云预约那半（短剧之家目录、临时开通码、设备凭据）原版是私有服务，
/// 需要单独的接口资料，这里不碰，也不伪造请求。
///
/// 凭据与账号无关：记录只含公开的资源标识和标题，跟着追更列表一起存本机。
class ShortDramaFollow {
  const ShortDramaFollow({
    required this.key,
    required this.title,
    required this.siteKey,
    required this.vodId,
    this.poster = '',
    this.sourceName = '',
    this.season = 1,
    this.episode = 0,
    this.latest = '',
    this.addedAt = 0,
    this.checkedAt = 0,
    this.hasUpdate = false,
    this.updateKind = '',
    this.lastFoundAt = 0,
  });

  final String key;
  final String title;

  /// 站点标识与资源 id，用于重放 detail 查询。`siteKey` 为空的记录无法重拉，
  /// 界面必须说明原因，而不是静默假装检查过。
  final String siteKey;
  final String vodId;
  final String poster;
  final String sourceName;

  /// 加入时记下的季/集快照。整季上新与逐集更新都靠这两个数比对。
  final int season;
  final int episode;

  /// 资源自己报的最新文案（如「第40集」「全30集」），仅用于展示。
  final String latest;

  final int addedAt;
  final int checkedAt;

  /// 发现过更新且用户还没进追更页看过。进入后清掉，等价于原版红点已读。
  final bool hasUpdate;

  /// 最近一次发现的更新类型：'season' 整季上新 / 'episode' 逐集更新 / '' 无。
  /// 1.1.9 明文「新季上线 ·」「已更新，共 N 集」靠它区分展示。
  final String updateKind;

  /// 最近一次发现更新的时刻（毫秒），用于「最后更新：」文案。
  final int lastFoundAt;

  /// 更新提示文案。没发现过更新时不显示，避免把「已记录 N 集」误说成更新。
  String get updateLabel {
    if (updateKind == 'season') return '新季上线 · 第 $season 季';
    if (updateKind == 'episode') return '已更新，共 $episode 集';
    return '';
  }

  static String keyOf(MediaItem item) =>
      'short-drama|${item.siteKey ?? ''}|${item.id}';

  /// 从一条真实详情记录建快照。集数优先用剧集列表长度，其次解析 [latest]。
  factory ShortDramaFollow.fromMedia(
    MediaItem item, {
    required int nowMs,
    int? season,
    int? episode,
  }) =>
      ShortDramaFollow(
        key: keyOf(item),
        title: item.title,
        siteKey: item.siteKey ?? '',
        vodId: item.id,
        poster: item.image ?? '',
        sourceName: item.sourceName ?? '',
        season: season ?? parseSeason(item),
        episode: episode ?? parseEpisode(item),
        latest: item.latest ?? '',
        addedAt: nowMs,
      );

  ShortDramaFollow copyWith({
    int? season,
    int? episode,
    String? latest,
    int? checkedAt,
    bool? hasUpdate,
    String? updateKind,
    int? lastFoundAt,
  }) =>
      ShortDramaFollow(
        key: key,
        title: title,
        siteKey: siteKey,
        vodId: vodId,
        poster: poster,
        sourceName: sourceName,
        season: season ?? this.season,
        episode: episode ?? this.episode,
        latest: latest ?? this.latest,
        addedAt: addedAt,
        checkedAt: checkedAt ?? this.checkedAt,
        hasUpdate: hasUpdate ?? this.hasUpdate,
        updateKind: updateKind ?? this.updateKind,
        lastFoundAt: lastFoundAt ?? this.lastFoundAt,
      );

  Map<String, dynamic> toJson() => {
    'key': key,
    'title': title,
    'siteKey': siteKey,
    'vodId': vodId,
    'poster': poster,
    'sourceName': sourceName,
    'season': season,
    'episode': episode,
    'latest': latest,
    'addedAt': addedAt,
    'checkedAt': checkedAt,
    'hasUpdate': hasUpdate,
    'updateKind': updateKind,
    'lastFoundAt': lastFoundAt,
  };

  factory ShortDramaFollow.fromJson(Map<String, dynamic> json) =>
      ShortDramaFollow(
        key: json['key'] as String? ?? '',
        title: json['title'] as String? ?? '',
        siteKey: json['siteKey'] as String? ?? '',
        vodId: json['vodId'] as String? ?? '',
        poster: json['poster'] as String? ?? '',
        sourceName: json['sourceName'] as String? ?? '',
        season: json['season'] as int? ?? 1,
        episode: json['episode'] as int? ?? 0,
        latest: json['latest'] as String? ?? '',
        addedAt: json['addedAt'] as int? ?? 0,
        checkedAt: json['checkedAt'] as int? ?? 0,
        hasUpdate: json['hasUpdate'] as bool? ?? false,
        updateKind: json['updateKind'] as String? ?? '',
        lastFoundAt: json['lastFoundAt'] as int? ?? 0,
      );

  /// 「第2季」「S02」「Season 2」都算季；取不到按 1 季，不当成更新。
  static int parseSeason(MediaItem item) {
    final text = '${item.title} ${item.latest ?? ''}';
    final matched = RegExp(r'(?:第\s*(\d+)\s*季|S(\d{1,2})|Season\s*(\d+))',
            caseSensitive: false)
        .firstMatch(text);
    if (matched == null) return 1;
    for (final group in matched.groups([1, 2, 3])) {
      if (group != null) return int.tryParse(group) ?? 1;
    }
    return 1;
  }

  /// 剧集列表长度最可靠；资源只给「更新至第40集」时退回解析文案。
  static int parseEpisode(MediaItem item) {
    var count = item.episodes.length;
    if (count <= 0) {
      for (final line in item.playLines) {
        if (line.episodes.length > count) count = line.episodes.length;
      }
    }
    if (count > 0) return count;
    final text = item.latest ?? '';
    final matched = RegExp(r'(?:更新至|全|第)\s*(\d+)\s*集').firstMatch(text);
    return matched == null ? 0 : int.tryParse(matched.group(1) ?? '') ?? 0;
  }
}

/// 一次检查的结果。逐条记录成功/失败，网络失败的那条保留原记录。
class ShortDramaCheckResult {
  const ShortDramaCheckResult({
    required this.entries,
    required this.updatedKeys,
    required this.failedKeys,
  });

  final List<ShortDramaFollow> entries;
  final Set<String> updatedKeys;
  final Set<String> failedKeys;

  int get updatedCount => updatedKeys.length;
}

/// 用真实资源重拉详情，检查短剧是否有整季上新或逐集更新。
///
/// [detailFetcher] 是 AppStore.detailReal 的替换点：传入只有站点/资源 id 的
/// 最小 MediaItem，由真实源层解析出完整详情。测试可注入假 fetcher。
class ShortDramaChecker {
  const ShortDramaChecker({required this.detailFetcher});

  final Future<MediaItem?> Function(MediaItem item) detailFetcher;

  Future<ShortDramaCheckResult> checkAll(
    List<ShortDramaFollow> follows, {
    required int nowMs,
  }) async {
    final entries = <ShortDramaFollow>[];
    final updated = <String>{};
    final failed = <String>{};

    for (final follow in follows) {
      if (follow.siteKey.isEmpty || follow.vodId.isEmpty) {
        failed.add(follow.key);
        entries.add(follow);
        continue;
      }
      try {
        final fresh = await detailFetcher(MediaItem(
          id: follow.vodId,
          title: follow.title,
          siteKey: follow.siteKey,
          sourceName: follow.sourceName,
        ));
        if (fresh == null) {
          failed.add(follow.key);
          entries.add(follow);
          continue;
        }
        final season = ShortDramaFollow.parseSeason(fresh);
        final episode = ShortDramaFollow.parseEpisode(fresh);
        final seasonUp = season > follow.season;
        final episodeUp = episode > follow.episode;
        final changed = seasonUp || episodeUp;
        if (changed) updated.add(follow.key);
        // 整季与逐集同时发生时按整季记，提示更准确；没变化就保留上一次的
        // 更新类型与发现时刻，让「已更新，共 N 集 / 最后更新」稳定展示。
        entries.add(follow.copyWith(
          season: seasonUp ? season : follow.season,
          episode: episodeUp ? episode : follow.episode,
          latest: fresh.latest ?? follow.latest,
          checkedAt: nowMs,
          hasUpdate: changed || follow.hasUpdate,
          updateKind: changed
              ? (seasonUp ? 'season' : 'episode')
              : follow.updateKind,
          lastFoundAt: changed ? nowMs : follow.lastFoundAt,
        ));
      } on Object {
        // 网络或源解析失败时保留原记录与原快照，下一次还能重新检查。
        failed.add(follow.key);
        entries.add(follow);
      }
    }

    return ShortDramaCheckResult(
      entries: entries,
      updatedKeys: updated,
      failedKeys: failed,
    );
  }
}
