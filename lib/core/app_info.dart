/// Product identity in one place, so the name never drifts between the window
/// title, the title bar and the about row in settings.
abstract final class LcbAppInfo {
  /// Product name shown to users. Dart package names stay snake_case, so the
  /// display name is kept here rather than derived from `package:` metadata.
  static const name = 'LaiCuiBa';

  /// The published bundle's exact version (including a `-dev.N` suffix on
  /// develop builds). CI injects it with `--dart-define=LCB_VERSION=...`;
  /// local runs and tests fall back to the release version.
  static const version = String.fromEnvironment(
    'LCB_VERSION',
    defaultValue: '0.5.7',
  );
  static const build = 33;

  /// 「设置 → 关于 → 联系我们」的 QQ 群，对齐 1.1.9 的点击加群 / 长按复制群号。
  /// 两个值必须成对维护：副标题显示群号，点击打开对应的邀请链接。
  static const qqGroupNumber = '1135140690';
  static const qqInviteUrl = 'https://qm.qq.com/q/R1e0Bm4Nqe';
}
