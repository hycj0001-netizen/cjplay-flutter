/// The outcome of asking one site for real data.
///
/// This is deliberately separate from [ProbeReport]: checking a source answers
/// "can this source give me anything", while checking a site answers "is this
/// particular interface still alive". A source with a hundred sites needs the
/// second question asked a hundred times, each with its own verdict.
class SiteProbeReport {
  const SiteProbeReport({
    required this.ok,
    this.latencyMs = 0,
    this.count = 0,
    this.error,
  });

  /// [count] is the number of categories the site answered with -- enough to
  /// know it is usable without walking every category the way a source probe
  /// does.
  factory SiteProbeReport.success({
    required int latencyMs,
    required int count,
  }) => SiteProbeReport(ok: true, latencyMs: latencyMs, count: count);

  factory SiteProbeReport.failure(
    String message, {
    int latencyMs = 0,
  }) => SiteProbeReport(ok: false, latencyMs: latencyMs, error: message);

  final bool ok;
  final int latencyMs;
  final int count;
  final String? error;

  /// One short line for the toast after a single-site check.
  String get detail => ok
      ? '$latencyMs ms · $count 个分类'
      : (error ?? '没有返回分类');
}
