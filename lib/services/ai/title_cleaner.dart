/// 集名与标题净化（对齐 BieCuiLe 1.1.9 的 `title_cleaner` / `episode_cleaner`）。
///
/// 网盘资源常把标题写乱来躲审核（在字间插符号、堆清晰度标签、季集号写进片名）。
/// 这里只做**本地规则**：去掉插进去的符号、清晰度编码标签，认出季集号；
/// 没配置大模型或 AI 出错时用这一层，配置了大模型由 [AiTitleCleaner] 再补。
///
/// 纯函数、无副作用、不依赖平台：改显示，不影响播放和续播。
library;

/// 净化后的结构结果。
class CleanedTitle {
  const CleanedTitle({
    required this.original,
    required this.name,
    required this.display,
    this.season,
    this.episode,
  });

  final String original;
  /// 去掉季集号与标签后的片名。
  final String name;
  /// 展示用文本（片名 + 规范季集号）。
  final String display;
  final int? season;
  final int? episode;

  bool get hasEpisode => episode != null;
}

class TitleCleaner {
  TitleCleaner._();

  /// 清晰度、编码、来源、语言标记等噪声标签。
  /// 只在独立 token 或成对括号里匹配，避免误伤片名里的字。
  static final RegExp _qualityTag = RegExp(
    r'(?:'
    r'2160p|1080p|720p|480p|4k|8k|hdr10\+?|hdr|dv|dolby[ -]?vision|'
    r'web-?dl|web-?rip|bluray|bdrip|brrip|hdtv|remux|ts|tc|'
    r'x264|x265|h\.?264|h\.?265|hevc|av1|10bit|'
    r'ddp?5\.1|dts|aac|ac3|truehd|atmos|全景声|杜比|'
    r'国语|粤语|中字|双语|简繁|无删减|未删减|高清|超清|蓝光|修复版?|独家|'
    r'ma10p|ma5p'
    r')',
    caseSensitive: false,
  );

  /// S01E12 / s1e12 / S01EP12。
  static final RegExp _sxxexx = RegExp(
    r'\bS(\d{1,3})\s*E(?:P)?\s*(\d{1,4})\b',
    caseSensitive: false,
  );
  /// 第1季第12集 / 第1季12集 / 1季12集 / 1季12。
  static final RegExp _cnSeasonEpisode = RegExp(
    r'(?:第\s*)?(\d{1,3})\s*季\s*(?:第\s*)?(\d{1,4})\s*集?',
  );
  /// 第12集 / 12集 / EP12 / E12。
  /// 中文「集」后不能用 \b（中文不是 word 字符），改用负向前瞻挡住「集数」类词。
  static final RegExp _episodeOnly = RegExp(
    r'(?:第\s*)?(\d{1,4})\s*集(?!数)|\bE(?:P)?\s*(\d{1,4})\b',
    caseSensitive: false,
  );
  /// 单独季号：第2季 / S2。
  static final RegExp _seasonOnly = RegExp(
    r'(?:第\s*)?(\d{1,3})\s*季\b|\bS(\d{1,3})\b',
    caseSensitive: false,
  );

  /// 净化片名/搜索结果标题：去符号、去标签、去季集号，只留片名。
  static String cleanTitle(String raw) => parse(raw).name;

  /// 解析标题，给出片名、季集号与规范展示文本。
  static CleanedTitle parse(String raw) {
    final original = raw.trim();
    if (original.isEmpty) {
      return const CleanedTitle(original: '', name: '', display: '');
    }

    int? season;
    int? episode;

    final sxx = _sxxexx.firstMatch(original);
    if (sxx != null) {
      season = int.tryParse(sxx.group(1)!);
      episode = int.tryParse(sxx.group(2)!);
    } else {
      final cse = _cnSeasonEpisode.firstMatch(original);
      if (cse != null) {
        season = int.tryParse(cse.group(1)!);
        episode = int.tryParse(cse.group(2)!);
      } else {
        final ep = _episodeOnly.firstMatch(original);
        if (ep != null) {
          episode = int.tryParse(ep.group(1) ?? ep.group(2) ?? '');
        }
        final sn = _seasonOnly.firstMatch(original);
        if (sn != null) season = int.tryParse(sn.group(1) ?? sn.group(2) ?? '');
      }
    }

    // 去掉季集号片段，再去掉清晰度标签，最后去掉插进中文之间的符号。
    var text = original
        .replaceAll(_sxxexx, ' ')
        .replaceAll(_cnSeasonEpisode, ' ')
        .replaceAll(_episodeOnly, ' ')
        .replaceAll(_seasonOnly, ' ')
        .replaceAll(_qualityTag, ' ');
    text = _stripInsertedSymbols(text);
    final name = _collapse(text);

    return CleanedTitle(
      original: original,
      name: name,
      display: _compose(name, season, episode),
      season: season,
      episode: episode,
    );
  }

  /// 集名净化：认出季集号并按 [onlyEpisodeNumber] 决定展示形态。
  /// 认不出集号时按 [index]（从 0 起）顺序对应，输出「第 N 集」。
  static String cleanEpisode(
    String raw, {
    required int index,
    bool onlyEpisodeNumber = false,
  }) {
    final parsed = parse(raw);
    final ep = parsed.episode ?? index + 1;
    if (onlyEpisodeNumber) return '第$ep集';
    if (parsed.episode == null) {
      // 原标题没有集号：去掉噪声后按列表顺序补一个集号。
      final name = parsed.name;
      return name.isEmpty ? '第$ep集' : '$name 第$ep集';
    }
    // 认出集号：保留规范季集号形态（S01E03），片名为空时 _compose 会只留季集号。
    return _compose(parsed.name, parsed.season, ep);
  }

  /// 拼回片名 + 规范季集号。无季号时用中文「第N集」，有季号时用 SxxExx。
  static String _compose(
    String name,
    int? season,
    int? episode, {
    String fallback = '',
  }) {
    if (episode == null) return name;
    final tail = season == null
        ? '第$episode集'
        : 'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';
    if (name.isEmpty) return fallback.isNotEmpty ? fallback : tail;
    return '$name $tail';
  }

  /// 去掉被插进中文之间的孤立符号与空格。
  /// 保留片名中真实存在的英文/数字/词间空格（如 "The Last of Us"）与连字符。
  static String _stripInsertedSymbols(String text) {
    // 明确的噪声符号一律去掉；连字符/点/下划线在英文里合法，不动。
    var out = text.replaceAll(RegExp(r'[%*#|^~·•◆◇★☆\\/]'), '');
    const cjk = '[\\u4e00-\\u9fff]';
    // 中文之间的插入空格（躲审核常写成「生 活 大 爆 炸」）。
    out = out.replaceAll(RegExp('(?<=$cjk)\\s+(?=$cjk)'), '');
    // 中文与数字之间的插入空格。
    out = out.replaceAll(RegExp('(?<=$cjk)\\s+(?=\\d)'), '');
    out = out.replaceAll(RegExp('(?<=\\d)\\s+(?=$cjk)'), '');
    return out;
  }

  static String _collapse(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();
}
