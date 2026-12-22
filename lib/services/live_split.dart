import '../models/models.dart';
import 'site_parser.dart';

/// Turns a config's `lives` array into one 直播 source per playlist.
///
/// FongMi shows each playlist as an independent card beside the VOD source
/// (饭太硬 /tv yields five: 综合, Kimentanm, 虎牙一起看, 斗鱼一起看, YY轮播),
/// each with its own latency and channel count. Mirroring that shape here
/// means adding one subscription produces the same set of cards.
///
/// Ids are derived from the parent source id and the entry index so a
/// re-check can find and refresh them instead of duplicating them. The group
/// name matches 原版's 「饭太硬 直播」; the card itself shows the playlist name.
/// For a ZIP package the parent's group is the package name (小虎斑), not the
/// config file name (tvbox), so the live card lands in 「小虎斑 直播」.
String liveGroupBase(String name, String groupName) {
  final group = groupName.trim();
  return group.isEmpty ? name.trim() : group;
}

List<SourceInfo> liveSourcesFrom(
  List<LiveEntry> entries, {
  required String parentId,
  required String parentName,
}) {
  final group = '${parentName.trim()} 直播';
  final out = <SourceInfo>[];
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (!entry.valid) continue;
    out.add(
      SourceInfo(
        id: '${parentId}_live_$i',
        type: 'live',
        name: entry.name,
        url: entry.url,
        // Channel count is filled by probeLiveSource on 检测, same as any
        // other live card. Do not guess it here.
        groupName: group,
      ),
    );
  }
  return out;
}

/// Stable id of the live card the [index]-th playlist of [parentId] becomes.
/// Exposed so the import path can recognise sources it created earlier.
String liveSourceId(String parentId, int index) => '${parentId}_live_$index';

/// Parent id encoded in a live card id, or null for a standalone live source.
String? liveParentIdOf(String id) {
  final match = RegExp(r'^(.*)_live_(\d+)$').firstMatch(id);
  return match?.group(1);
}
