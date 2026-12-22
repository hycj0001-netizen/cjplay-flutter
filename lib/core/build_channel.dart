/// Build channel baked into the branch that produces the bundle.
///
/// Official releases are built from master and keep [release]; develop builds
/// change [name] to [develop] in a develop-only commit, so the app checks the
/// pre-release feed without needing another build argument.
abstract final class LcbBuildChannel {
  static const release = 'release';
  static const develop = 'develop';
  static const name = release;

  static bool get isDevelop => name == develop;
}
