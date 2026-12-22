/// Removes ad pods that an upstream CDN splices into an HLS playlist.
///
/// The LZ line of 尚公主 currently serves a media playlist that literally
/// contains `# ppvod-ad-injected v1`, then seven TS segments from a different
/// video directory, then a second discontinuity. mpv honours that splice: it
/// shows the ad, reports a new timeline and the progress bar lands back at
/// 00:00. The stream itself is fine — only the playlist is polluted.
///
/// Two splice shapes are handled, both conservatively:
///
///  1. A marker plus segments hosted under a different directory prefix
///     (the LZ line of 尚公主). Drop the marker, the foreign-prefix segments,
///     and the adjacent discontinuities.
///  2. No marker and the ad lives in the same directory under hash-named
///     segments (the 高清线路1 of 尚公主). Here the ad is framed by a run of
///     discontinuities only 2-3 segments apart, while the show's own
///     discontinuities are always >= 5 segments apart. Drop that whole run.
///  3. No marker, hash-named segments, and only a few discontinuities, but one
///     short gap of 2-8 segments isolated between much longer show stretches
///     (the FF line of 尚公主: gaps 89 / 5 / 330 / 4 segments). The regular
///     lines are safe: RY has 116 gaps of exactly 6 and LZ's gaps are 7/7/420,
///     none of which has the required long neighbours on both sides.
///  4. No marker, a pre-roll pod served from a different directory (the
///     ytm3u8 line: ad under /20261117/.../870kb/hls/, show under
///     /20261201/.../1500kb/hls/, one discontinuity after the pod). The ad is
///     the *first* segment, so a reference-based prefix vote is biased toward
///     it; directory votes identify the show instead.
///
/// In every case the discontinuities around a removed pod go with it: the
/// show's TS timestamps already run on one continuous clock, and it is the
/// discontinuity that makes mpv restart its timeline at 00:00.
class HlsAdFilter {
  const HlsAdFilter();

  /// Cleans one playlist fetched from [source].
  ///
  /// [rewritePlaylist] is applied to nested master-playlist URLs so those are
  /// cleaned as well; media segment URLs are only made absolute, because
  /// proxying every TS chunk would double the hop count for no benefit.
  String clean(
    String text, {
    required Uri source,
    required String Function(Uri uri) rewritePlaylist,
  }) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    if (!lines.any((line) => line.startsWith('#EXTM3U'))) return text;

    final master = lines.any((line) => line.startsWith('#EXT-X-STREAM-INF'));
    if (master) return _cleanMaster(lines, source, rewritePlaylist);
    return _cleanMedia(lines, source);
  }

  String _cleanMaster(
    List<String> lines,
    Uri source,
    String Function(Uri uri) rewritePlaylist,
  ) {
    final out = <String>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.startsWith('#')) {
        out.add(_rewriteUriAttribute(line, source, rewritePlaylist));
        continue;
      }
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        out.add(line);
        continue;
      }
      final uri = _resolve(source, trimmed);
      out.add(uri == null ? line : rewritePlaylist(uri));
    }
    return out.join('\n');
  }

  String _cleanMedia(List<String> lines, Uri source) {
    final remove = <int>{};

    for (var i = 0; i < lines.length; i++) {
      if (_isAdMarker(lines[i])) remove.add(i);
    }

    final segments = <({int info, int uri, Uri resolved})>[];
    for (var i = 0; i + 1 < lines.length; i++) {
      if (!lines[i].startsWith('#EXTINF:')) continue;
      final uri = _resolve(source, lines[i + 1].trim());
      if (uri != null) segments.add((info: i, uri: i + 1, resolved: uri));
    }

    if (segments.length >= 4) {
      final prefix = _dominantPrefix(
        segments.map((e) => e.resolved.toString()).toList(),
      );
      if (prefix.isNotEmpty) {
        for (final segment in segments) {
          if (!segment.resolved.toString().startsWith(prefix)) {
            remove.add(segment.info);
            remove.add(segment.uri);
          }
        }
      }
    }

    // Shape 2: no marker / no foreign prefix, but a tight run of
    // discontinuities (2-3 segments apart) frames an injected pod. The show's
    // own discontinuities are >= 5 segments apart, so this is unambiguous.
    _removeTightDiscontinuityPods(lines, remove);

    // Shape 3: a single short gap isolated between long show stretches, with
    // no marker and no foreign prefix to identify the ad by.
    _removeIsolatedShortPods(lines, remove);

    // A discontinuity that sits next to a dropped segment belongs to the ad
    // pod. Keeping it would tell mpv to restart its timeline for no reason.
    for (var i = 0; i < lines.length; i++) {
      if (remove.contains(i) || !lines[i].startsWith('#EXT-X-DISCONTINUITY')) {
        continue;
      }
      if (_touchesRemoved(remove, lines, i)) remove.add(i);
    }

    final out = <String>[];
    for (var i = 0; i < lines.length; i++) {
      if (remove.contains(i)) continue;
      final line = lines[i];
      if (!line.startsWith('#') && line.trim().isNotEmpty) {
        final uri = _resolve(source, line.trim());
        out.add(uri?.toString() ?? line);
      } else {
        out.add(_rewriteUriAttribute(line, source, (uri) => uri.toString()));
      }
    }
    return out.join('\n');
  }

  /// Shape 2: some CDNs splice the ad into the same directory with hash-named
  /// segments and no marker at all. The only trace is a run of discontinuities
  /// only 2-3 segments apart; the show's own boundaries are always >= 5
  /// segments apart (verified on 尚公主 高清线路1: 699 segments, 106
  /// discontinuities, two 3-disc runs at 297.88s and 1516s wrapping the
  /// 澳门新葡京 pods). Drop such a run and everything it wraps.
  static void _removeTightDiscontinuityPods(
    List<String> lines,
    Set<int> remove,
  ) {
    final discs = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith('#EXT-X-DISCONTINUITY')) discs.add(i);
    }
    if (discs.length < 2) return;

    int gaps(int a, int b) {
      var n = 0;
      for (var i = a + 1; i < b; i++) {
        if (lines[i].startsWith('#EXTINF:')) n++;
      }
      return n;
    }

    var i = 0;
    while (i + 1 < discs.length) {
      final gap = gaps(discs[i], discs[i + 1]);
      if (gap < 1 || gap >= 5) {
        i++;
        continue;
      }
      var end = i + 1;
      while (end + 1 < discs.length) {
        final next = gaps(discs[end], discs[end + 1]);
        if (next < 1 || next >= 5) break;
        end++;
      }
      // Require a RUN of at least two tight gaps (3 discs). A lone short
      // gap is left alone so an unusual-but-legit boundary is never cut.
      if (end < i + 2) {
        i++;
        continue;
      }
      for (var d = i; d <= end; d++) {
        remove.add(discs[d]);
      }
      for (var line = discs[i] + 1; line < discs[end]; line++) {
        if (!lines[line].startsWith('#EXTINF:')) continue;
        remove.add(line);
        if (line + 1 < lines.length && !lines[line + 1].startsWith('#')) {
          remove.add(line + 1);
        }
      }
      i = end + 1;
    }
  }

  /// Shape 3: some CDNs splice the ad as one short run of hash-named segments
  /// and only two discontinuities around it, so there is no tight run of
  /// markers like shape 2. The give-away is that the short gap is isolated:
  /// both neighbours (the show before and after) are >= 20 segments long.
  ///
  /// Verified against 尚公主: FF has gaps [89, 5, 330, 4] -> both pods found;
  /// RY has 115 gaps of exactly 6 (no long neighbour), LZ has [7, 7, 420]
  /// (the short gaps touch each other), HD1 has mostly 5 with tight runs already
  /// handled by shape 2 -> none of them match. A pod at the very end (no right
  /// neighbour) is still caught as long as its left neighbour is long.
  static void _removeIsolatedShortPods(
    List<String> lines,
    Set<int> remove,
  ) {
    final discs = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith('#EXT-X-DISCONTINUITY')) discs.add(i);
    }
    if (discs.length < 2) return;

    final gaps = <int>[];
    for (var i = 0; i + 1 < discs.length; i++) {
      var n = 0;
      for (var line = discs[i] + 1; line < discs[i + 1]; line++) {
        if (lines[line].startsWith('#EXTINF:')) n++;
      }
      gaps.add(n);
    }

    for (var i = 0; i < gaps.length; i++) {
      final gap = gaps[i];
      if (gap < 2 || gap > 8) continue;
      final neighbours = <int>[];
      if (i > 0) neighbours.add(gaps[i - 1]);
      if (i + 1 < gaps.length) neighbours.add(gaps[i + 1]);
      if (neighbours.isEmpty || neighbours.any((n) => n < 20)) continue;

      // This gap is an ad pod: drop both framing discontinuities and every
      // segment between them. The show's own PTS then runs continuously.
      remove.add(discs[i]);
      remove.add(discs[i + 1]);
      for (var line = discs[i] + 1; line < discs[i + 1]; line++) {
        if (!lines[line].startsWith('#EXTINF:')) continue;
        remove.add(line);
        if (line + 1 < lines.length && !lines[line + 1].startsWith('#')) {
          remove.add(line + 1);
        }
      }
    }
  }

  static bool _isAdMarker(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('#') || trimmed.startsWith('#EXTINF:')) {
      return false;
    }
    return RegExp(
      r'ppvod-ad-injected|ad[-_ ]?injected|ad[-_ ]?pod|mid[-_ ]?roll|广告注入',
      caseSensitive: false,
    ).hasMatch(trimmed);
  }

  static bool _touchesRemoved(Set<int> remove, List<String> lines, int index) {
    for (var i = index - 1; i >= (index - 3 < 0 ? 0 : index - 3); i--) {
      if (remove.contains(i)) return true;
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty || trimmed.startsWith('#EXTINF:')) continue;
      break;
    }
    for (var i = index + 1; i < lines.length && i <= index + 3; i++) {
      if (remove.contains(i)) return true;
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty || trimmed.startsWith('#EXTINF:')) continue;
      break;
    }
    return false;
  }

  /// The directory shared by a clear majority of the segments.
  ///
  /// A pre-roll ad breaks any first-segment-anchored prefix: the ad directory
  /// and the show directory share only a stub like `/2026...20261`, which both
  /// sides satisfy, so nothing is dropped. Voting on whole directories instead
  /// makes the injected minority lose regardless of where it sits in the list.
  /// The 60% threshold keeps an evenly split / multi-directory stream intact.
  static String _dominantPrefix(List<String> uris) {
    if (uris.isEmpty) return '';
    final counts = <String, int>{};
    for (final uri in uris) {
      final slash = uri.lastIndexOf('/');
      final dir = slash < 0 ? '' : uri.substring(0, slash + 1);
      counts[dir] = (counts[dir] ?? 0) + 1;
    }
    final needed = (uris.length * 0.6).ceil();
    var best = '';
    var bestCount = 0;
    for (final entry in counts.entries) {
      if (entry.value < needed) continue;
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
      }
    }
    return best;
  }

  static Uri? _resolve(Uri source, String reference) {
    if (reference.isEmpty || reference.startsWith('#')) return null;
    return Uri.tryParse(reference)?.resolveUrisFromBase(source);
  }

  static String _rewriteUriAttribute(
    String line,
    Uri source,
    String Function(Uri uri) rewrite,
  ) {
    if (!line.startsWith('#') || !line.contains('URI="')) return line;
    return line.replaceAllMapped(RegExp(r'URI="([^"]+)"'), (match) {
      final uri = _resolve(source, match.group(1) ?? '');
      return uri == null ? match.group(0) ?? '' : 'URI="${rewrite(uri)}"';
    });
  }
}

extension on Uri {
  Uri resolveUrisFromBase(Uri base) => base.resolve(toString());
}
