/// Product identity in one place, so the name never drifts between the window
/// title, the title bar and the about row in settings.
///
/// [cjplay fork] 用户可见产品名/版本改为 cjplay 1.0.0 (100)。内部存储目录、
/// UA、Android 包名等仍保留上游 `LaiCuiBa` 标识，避免破坏已有数据与协议。
abstract final class LcbAppInfo {
  /// Product name shown to users. Dart package names stay snake_case, so the
  /// display name is kept here rather than derived from `package:` metadata.
  static const name = 'cjplay';

  /// The published bundle's exact version (including a `-dev.N` suffix on
  /// develop builds). CI injects it with `--dart-define=LCB_VERSION=...`;
  /// local runs and tests fall back to the release version.
  static const version = String.fromEnvironment(
    'LCB_VERSION',
    defaultValue: '1.0.0',
  );
  static const build = 100;

  /// 「联系我们」联系信息：cjplay 暂不保留上游 QQ 群与邀请链接（置空，不显示）。
  static const qqGroupNumber = '';
  static const qqInviteUrl = '';
}
