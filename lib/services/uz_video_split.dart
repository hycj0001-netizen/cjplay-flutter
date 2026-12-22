import 'dart:convert';

import '../models/models.dart';
import 'config_fetcher.dart';
import 'site_parser.dart';
import 'store.dart';

/// Turns an uzVideo extension catalogue into the sources this app can serve.
///
/// Such a document is not a TVBox config: most of its entries are uzVideo-
/// private JavaScript that no runtime here can run. Splitting out the two open
/// protocols (CMS interfaces and M3U channel lists) lets the usable part of the
/// subscription work instead of failing every check on a private script.
class UzVideoSplit {
  const UzVideoSplit._(this.sources, this.skipped);

  final List<SourceInfo> sources;
  final int skipped;

  bool get isEmpty => sources.isEmpty;

  String get cmsCountText =>
      '${sources.where((s) => s.type == 'cms').length} 个影视接口';
  String get liveCountText =>
      '${sources.where((s) => s.type == 'live').length} 个直播列表';

  String summary(String originalName) =>
      '$originalName：拆出 ${sources.length} 个可用源，跳过 $skipped 个不兼容的 uzVideo 插件';

  /// Builds one source per usable entry. CMS entries become `cms` sources with
  /// their interface stored as a site; M3U entries become `live` sources whose
  /// address the live catalogue reads directly.
  static UzVideoSplit from(
    UzVideoBundle bundle, {
    required String idSeed,
    String Function(int index)? idFor,
  }) {
    final sources = <SourceInfo>[];
    for (var i = 0; i < bundle.sites.length; i++) {
      final entry = bundle.sites[i];
      final id = idFor != null ? idFor(i) : '${idSeed}_uz_$i';
      if (entry.kind == 'cms') {
        sources.add(
          SourceInfo(
            id: id,
            type: 'cms',
            name: entry.name,
            url: entry.api,
            sites: [
              SiteInfo(
                key: 'cms_$i',
                name: entry.name,
                type: 'cms',
                api: entry.api,
              ),
            ],
            homeSite: 'cms_$i',
          ),
        );
      } else {
        sources.add(
          SourceInfo(
            id: id,
            type: 'live',
            name: entry.name,
            url: entry.api,
          ),
        );
      }
    }
    return UzVideoSplit._(sources, bundle.skipped);
  }

  /// Pulls [url] and splits it when it is an uzVideo catalogue. Returns null
  /// for every other document so callers can carry on with the normal path;
  /// the already-fetched result is reused when supplied.
  static Future<UzVideoSplit?> fromUrl(
    String url, {
    required String idSeed,
    FetchResult? fetched,
    String Function(int index)? idFor,
  }) async {
    final result = fetched ?? await fetchConfig(url);
    final raw = result.raw;
    if (raw == null) return null;
    final bundle = parseUzVideoBundle(raw);
    if (bundle == null || bundle.isEmpty) return null;
    return from(bundle, idSeed: idSeed, idFor: idFor);
  }

  /// Recognises uzVideo content that is already in hand (paste / file import).
  static UzVideoSplit? fromText(
    String text, {
    required String idSeed,
    String Function(int index)? idFor,
  }) {
    final bundle = parseUzVideoBundle(text);
    if (bundle == null || bundle.isEmpty) return null;
    return from(bundle, idSeed: idSeed, idFor: idFor);
  }

  /// Replaces [original] with the split sources in [store], and returns the
  /// user-facing line. The original is dropped so its private-script sites no
  /// longer take part in the home fan-out or get checked again.
  static Future<String> apply(
    AppStore store,
    SourceInfo original,
    UzVideoSplit split,
  ) async {
    for (final source in split.sources) {
      await store.addSource(source);
    }
    await store.removeSource(original.id);
    return split.summary(original.name);
  }
}

/// Stable seed for ids derived from a source address. Avoids exposing the
/// whole URL in persisted ids while keeping repeated imports distinct.
String uzVideoIdSeed(String url) {
  final bytes = utf8.encode(url.trim());
  var hash = 0;
  for (final byte in bytes) {
    hash = ((hash << 5) - hash + byte) | 0;
  }
  return 'uz${hash.abs()}';
}
