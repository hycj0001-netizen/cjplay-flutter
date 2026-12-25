import 'dart:convert';

import '../models/models.dart';
import 'config_fetcher.dart';
import 'source_catalogue.dart';

/// Test seam: the live list is plain text, so a test can hand the parser a
/// document without opening a socket.
typedef LiveTextFetcher =
    Future<({String? text, int latencyMs, String? error})> Function(String url);

/// One channel out of an M3U / TXT live list.
///
/// A channel may be declared more than once with different stream URLs (the
/// original shows those as 「18 条线路」 on one card, not 18 cards). [urls]
/// keeps every line; [url] is the first one for callers that only need one.
class LiveChannel {
  const LiveChannel({
    required this.name,
    required this.url,
    this.group,
    this.logo,
    this.urls = const [],
  });

  final String name;

  /// Primary (first) stream URL, kept for compatibility with single-line
  /// callers. [urls] is the authoritative list and always contains this one.
  final String url;

  /// `group-title` in M3U, `#genre#` in TXT. Null when the list has no groups.
  final String? group;

  /// `tvg-logo` in M3U — the channel's square station badge. Null on TXT lists
  /// and on M3U rows that carry no logo.
  final String? logo;

  /// All stream URLs declared for this channel, in list order.
  final List<String> urls;

  int get lineCount => urls.isEmpty ? 1 : urls.length;
}

/// Turns one M3U / TXT list into the rails the home page already knows how to
/// draw.
///
/// A live source has no sites and no detail action: the `#EXTINF` row *is* the
/// record, and its URL is already the stream. Keeping that URL on a play line
/// means the detail page and the player walk the same path as every other
/// source, while [MediaItem.live] tells the player there is no timeline.
class LiveCatalogue {
  const LiveCatalogue({LiveTextFetcher? fetch})
    : _fetch = fetch ?? fetchPlainText;

  final LiveTextFetcher _fetch;

  static const maxSections = 20;
  static const defaultGroup = '直播频道';

  Future<CatalogueFeed> load(SourceInfo source) async {
    final result = await _fetch(source.url);
    if (result.error != null) {
      return CatalogueFeed.failure(result.error!);
    }
    final channels = parseLiveChannels(result.text ?? '');
    if (channels.isEmpty) {
      return const CatalogueFeed.failure(
        '没读到频道，确认这是 M3U 或 TXT 直播列表',
      );
    }

    final groups = <String, List<LiveChannel>>{};
    for (final channel in channels) {
      final title = channel.group ?? defaultGroup;
      (groups[title] ??= []).add(channel);
    }
    final sections = <HomeSection>[];
    for (final entry in groups.entries.take(maxSections)) {
      if (sections.length >= maxSections) break;
      // Keep the whole group: its rail shows a sample, and 「查看全部」opens
      // this same list as a grid. Truncating here used to hide channels from
      // both, with no way to reach the rest.
        sections.add(
        HomeSection(
          title: entry.key,
          items: [
            for (final channel in entry.value)
              liveChannelItem(channel, source.name),
          ],
        ),
      );
    }
    final shown = sections.fold<int>(0, (sum, s) => sum + s.items.length);
    return CatalogueFeed(
      sections: sections,
      siteName: source.name,
      note: shown < channels.length
          ? '只显示前 ${sections.length} 个分组（一共 ${channels.length} 个频道）'
          : null,
    );
  }

}

/// 把一个直播频道变成播放页能直接消费的条目。
///
/// 首页直播分组和「设置 → 直播管理」的频道列表共用这一份构造：同一条频道
/// 有多个流地址时是一张卡 + 「N 条线路」，集名与线路标签同源，播放页切线路
/// 才不会显示成一串「直播」。
MediaItem liveChannelItem(LiveChannel channel, String sourceName) {
    // 一条频道有 N 个流地址时，原版把它当一条频道、卡片副标题写「N 条线路」，
    // 详情页里可以逐条切换，而不是在首页铺 N 张同名卡。
    final lines = channel.urls.isEmpty ? [channel.url] : channel.urls;
    final subtitle = lines.length > 1
        ? '${lines.length} 条线路'
        : '直播';
    // 播放页选集面板读 MediaItem.episodes，线路切换读 PlayEpisode.label
    // （shell 用后者起播）。两处必须同源，否则选集里 N 条线路全显示成
    // 「直播」，看不出哪条是哪条。单线路时才写「直播」。
    final labels = [
      for (var i = 0; i < lines.length; i++)
        lines.length > 1 ? '线路${i + 1}' : '直播',
    ];
    return MediaItem(
      id: channel.url,
      title: channel.name,
      subtitle: subtitle,
      sourceName: sourceName,
      live: true,
      posterSeed: channel.name.hashCode,
      image: channel.logo,
      episodes: labels,
      playLines: [
        PlayLine(
          name: '直播',
          episodes: [
            for (var i = 0; i < lines.length; i++)
              PlayEpisode(label: labels[i], url: lines[i]),
          ],
        ),
      ],
    );
}

/// Parses M3U `#EXTINF` rows and TXT `名称,地址` rows alike.
///
/// `#EXTINF:-1 group-title="国际",名称` supplies both the group and the name;
/// `tvg-logo="..."` supplies the square station badge. Repeated rows for the
/// same group+name are folded into one [LiveChannel] with several [urls] (the
/// original labels those 「N 条线路」). A bare URL still becomes a channel named
/// after its host, which is better than silently dropping it.
List<LiveChannel> parseLiveChannels(String text) {
  final channels = <LiveChannel>[];
  // group+name -> index, so two streams for 「央视频道/CCTV1」 land on one card
  // while a same-named channel in a different group stays separate.
  final byKey = <String, int>{};
  final urlPattern = RegExp(r'https?://[^\s,]+');
  final quotedGroup = RegExp(r'group-title="([^"]*)"', caseSensitive: false);
  final bareGroup = RegExp(r'group-title=([^,]+)', caseSensitive: false);
  final quotedLogo = RegExp(r'tvg-logo="([^"]*)"', caseSensitive: false);
  final bareLogo = RegExp(r'tvg-logo=([^,\s]+)', caseSensitive: false);
  String? pendingName;
  String? pendingGroup;
  String? pendingLogo;

  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final upper = line.toUpperCase();
    if (upper.startsWith('#EXTM3U')) continue;
    if (upper.startsWith('#EXTINF')) {
      final comma = line.indexOf(',');
      pendingName = comma >= 0 ? line.substring(comma + 1).trim() : null;
      final quoted = quotedGroup.firstMatch(line)?.group(1)?.trim();
      final bare = bareGroup.firstMatch(line)?.group(1)?.trim();
      pendingGroup = (quoted ?? bare)?.isEmpty == true
          ? null
          : (quoted ?? bare);
      final logoQuoted = quotedLogo.firstMatch(line)?.group(1)?.trim();
      final logoBare = bareLogo.firstMatch(line)?.group(1)?.trim();
      pendingLogo = (logoQuoted ?? logoBare)?.isEmpty == true
          ? null
          : (logoQuoted ?? logoBare);
      continue;
    }
    if (upper.startsWith('#GENRE#')) {
      final group = line.substring('#GENRE#'.length).trim();
      pendingGroup = group.isEmpty ? null : group;
      continue;
    }
    if (line.startsWith('#')) continue;

    final match = urlPattern.firstMatch(line);
    if (match == null) continue;
    final url = match.group(0)!.replaceAll('"', '').replaceAll("'", '');
    var name = pendingName;
    if (name == null || name.isEmpty) {
      final prefix = line
          .substring(0, match.start)
          .replaceAll(RegExp(r'[,#]+$'), '')
          .trim();
      name = prefix.isEmpty ? _hostOf(url) : prefix;
    }
    final key = '${pendingGroup ?? ''}\u0000$name';
    final existing = byKey[key];
    if (existing != null) {
      // Same channel, another stream. Keep the first logo if a later row
      // omits it, and append the URL in list order.
      final prev = channels[existing];
      channels[existing] = LiveChannel(
        name: prev.name,
        url: prev.url,
        group: prev.group,
        logo: prev.logo ?? pendingLogo,
        urls: [...prev.urls, url],
      );
    } else {
      byKey[key] = channels.length;
      channels.add(
        LiveChannel(
          name: name,
          url: url,
          group: pendingGroup,
          logo: pendingLogo,
          urls: [url],
        ),
      );
    }
    pendingName = null;
    pendingLogo = null;
  }
  return channels;
}

String _hostOf(String url) => Uri.tryParse(url)?.host ?? url;
