/// 播放中异常退出的本机取证记录。
///
/// key 用「作品 id + 集数」这类跨线路稳定的标识，不用播放地址：同一个视频
/// 换线路后地址会变，但解码器是否曾让它崩溃不会跟着变。
class CodecCompatEntry {
  const CodecCompatEntry({
    required this.key,
    required this.label,
    required this.at,
  });

  final String key;
  final String label;
  final int at;

  factory CodecCompatEntry.fromJson(Map<String, dynamic> json) =>
      CodecCompatEntry(
        key: (json['key'] as String?) ?? '',
        label: (json['label'] as String?) ?? '',
        at: (json['at'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'key': key,
        'label': label,
        'at': at,
      };
}

/// 「播放中异常退出」标记机制的纯逻辑部分。
///
/// 流程：进播放写 active 标记；正常退出清掉；下次启动仍留着就说明上次是异常
/// 退出，把那条视频记进兼容名单。这里的函数只做档位与名单运算，不碰
/// SharedPreferences，方便单测把「异常 → 降级 → 清记录 → 重试」整条链路反证。
class VideoCodecGuard {
  static const String direct = 'hardware';
  static const String copy = 'copy';
  static const String software = 'software';

  /// 全局设置与兼容记录的合成结果。用户已经选软解时软解优先，不然命中
  /// 兼容记录就退为拷贝式硬解；其余沿用全局设置。
  static String effectiveMode(String configured, {required bool compat}) {
    if (configured == software) return software;
    if (compat) return copy;
    if (configured.isEmpty) return direct;
    return configured;
  }

  /// 三档设置对应的 mpv hwdec 值。`auto-copy` 只挑会把帧拷回内存的硬解 API，
  /// 正是原版「拷贝式硬解」的语义；不含自定义 mpv.conf 的覆盖。
  static String hwdecFor(String mode) {
    if (mode == software) return 'no';
    if (mode == copy) return 'auto-copy';
    return 'auto-safe';
  }

  /// 把一次异常退出记到名单最前；同一条视频再次异常只更新时间，不会重复堆叠。
  static List<CodecCompatEntry> markAbnormal(
    List<CodecCompatEntry> entries, {
    required String key,
    required String label,
    required int at,
  }) {
    if (key.isEmpty) return List<CodecCompatEntry>.unmodifiable(entries);
    final next = <CodecCompatEntry>[
      CodecCompatEntry(key: key, label: label, at: at),
      ...entries.where((e) => e.key != key),
    ];
    // 只留最近 50 条，免得长期用下来这份记录无限膨胀。
    return next.take(50).toList(growable: false);
  }

  /// key 为空表示清空全部；否则只清这一条，让这条视频下次再用直出硬解试一次。
  static List<CodecCompatEntry> clear(
    List<CodecCompatEntry> entries, {
    String? key,
  }) {
    if (key == null) return const <CodecCompatEntry>[];
    return entries.where((e) => e.key != key).toList(growable: false);
  }
}
