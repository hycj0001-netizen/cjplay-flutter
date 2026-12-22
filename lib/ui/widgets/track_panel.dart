import 'package:flutter/material.dart';

import '../../services/track_choice.dart';
import 'player_panel_chrome.dart';

/// 线路 / 画质 / 声音三组选项本身，不带弹层外壳。
///
/// 播放页把它直接放在选集抽屉的剧集列表上方：正常情况下最多只有一条
/// 线路可切，占一两行；画质（多条视频轨）和声音（多条音轨）只在真的
/// 有选择时才出现，一条流时不会摆假选项。
///
/// 三组都只在真的有的选时才出现——一条视频轨的「画质」、只有一个语言音轨的
/// 「声音」都是假选项，摆上去只会让人以为点错了。
class TrackSections extends StatelessWidget {
  const TrackSections({
    super.key,
    required this.choices,
    this.lines = const [],
    this.lineIndex = 0,
    this.onLine,
    this.onVideo,
    this.onAudio,
  });

  final TrackChoices choices;

  /// 源给的多条播放线路。只有一条（或没有）时不显示线路组——那时候换线路
  /// 等于重新解析同一个地址，白等一次。
  final List<String> lines;
  final int lineIndex;
  final ValueChanged<int>? onLine;

  final ValueChanged<TrackOption>? onVideo;
  final ValueChanged<TrackOption>? onAudio;

  /// 要不要摆线路/画质/音轨入口：有线路可换，或者有多条视频/音轨。
  static bool worthShowing({
    required TrackChoices choices,
    List<String> lines = const [],
    ValueChanged<int>? onLine,
  }) =>
      (lines.length > 1 && onLine != null) ||
      choices.hasVideoChoice ||
      choices.hasAudioChoice;

  bool get _hasLines => lines.length > 1 && onLine != null;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasLines) ...[
          const PanelGroupHeader('线路'),
          for (var i = 0; i < lines.length; i++)
            PanelRow(
              label: lines[i],
              selected: i == lineIndex,
              onTap: () => onLine!(i),
            ),
        ],
        if (choices.hasVideoChoice) ...[
          const PanelGroupHeader('画质'),
          for (final t in choices.video)
            PanelRow(
              label: t.label,
              detail: t.detail,
              selected: t.id == choices.videoId,
              onTap: () => onVideo?.call(t),
            ),
        ],
        if (choices.hasAudioChoice) ...[
          const PanelGroupHeader('声音'),
          for (final t in choices.audio)
            PanelRow(
              label: t.label,
              detail: t.detail,
              selected: t.id == choices.audioId,
              onTap: () => onAudio?.call(t),
            ),
        ],
      ],
    );
  }
}
