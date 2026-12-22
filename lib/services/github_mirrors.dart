/// Single registry of GitHub URL-prefix mirrors.
///
/// These are *URL prefixes*, not HTTP proxy settings: callers prepend the
/// prefix to a public GitHub URL. Do not confuse them with [NetworkSettings]'s
/// user-configured proxy, which applies to every HttpClient request.
///
/// Measured 2026-11-30 from this machine:
///   - gh-proxy.org: API 200/1.6s, used for both API and downloads
///   - ghfast.top:   API 403, works for release-file downloads only
///   - direct GitHub: 200/0.9s here, kept last for users who can reach it
/// gh-proxy.com was evaluated and rejected: it is the same service as
/// gh-proxy.org, so it adds no real redundancy. jsDelivr only serves repo
/// files (`@master/path`), not the Releases API or release assets.
library;

/// Prefixes that can serve GitHub release assets and raw files.
///
/// Order matters: most China-friendly first, direct GitHub last.
class GitHubMirrors {
  static const primary = 'https://gh-proxy.org/';
  static const downloadOnly = 'https://ghfast.top/';

  /// Candidate URLs for a public GitHub download, fastest/most reliable first.
  ///
  /// Mirrors are only prefixes: every candidate still points at the same
  /// upstream URL, so callers can hash-verify the bytes (Node installs do).
  static List<String> downloadUrls(String upstream) => [
    '$primary$upstream',
    '$downloadOnly$upstream',
    upstream,
  ];

  /// Candidate endpoints for the GitHub Releases API.
  ///
  /// ghfast is deliberately absent: it returns 403 for api.github.com.
  static List<Uri> apiEndpoints(String upstream) => [
    Uri.parse('$primary$upstream'),
    Uri.parse(upstream),
  ];

  /// True for hosts whose raw files are commonly blocked here.
  ///
  /// Kept here rather than in the callers so no business code has to spell out
  /// a mirror or a GitHub hostname.
  static bool isGithubFile(String url) {
    final text = url.trimLeft().toLowerCase();
    return text.startsWith('https://raw.githubusercontent.com/') ||
        text.startsWith('https://github.com/');
  }

  /// Candidate URLs for a plain-text document (M3U / TXT / config).
  ///
  /// GitHub files go through the same mirror list as downloads; every other
  /// address is tried exactly once so a local HTTP server is not sent through
  /// a public proxy.
  static List<String> documentUrls(String upstream) =>
      isGithubFile(upstream) ? downloadUrls(upstream) : [upstream];

  /// One accelerated URL for surfaces that open a link instead of downloading
  /// bytes themselves (e.g. 下载更新 in the update dialog).
  ///
  /// Only GitHub-owned hosts are rewritten. An already-proxied URL is returned
  /// as-is, making this idempotent, and non-GitHub links are left untouched.
  static String accelerated(String url) {
    if (url.startsWith(primary)) return url;
    if (url.startsWith('https://github.com/') ||
        url.startsWith('https://objects.githubusercontent.com/') ||
        url.startsWith('https://raw.githubusercontent.com/')) {
      return '$primary$url';
    }
    return url;
  }

  /// Accelerated URL for a file served from a GitHub Pages site.
  ///
  /// Our mirrors cannot proxy `*.github.io` (measured: gh-proxy 404, ghfast
  /// 403), but Pages publishes the very same bytes from the repository. Rewrite
  /// `https://user.github.io/repo/path` to that repo's raw URL and accelerate
  /// it, so single-URL surfaces (e.g. Image.network) get a usable copy.
  ///
  /// Non-Pages URLs are only passed through [accelerated], and an already
  /// proxied URL is left alone.
  static String githubPagesAsset(String url, {String branch = 'main'}) {
    if (url.startsWith(primary)) return url;
    final match = RegExp(
      r'^https://([A-Za-z0-9-]+)\.github\.io/([^/]+)/(.+)$',
    ).firstMatch(url);
    if (match == null) return accelerated(url);
    final raw =
        'https://raw.githubusercontent.com/${match.group(1)}/${match.group(2)}/$branch/${match.group(3)}';
    return accelerated(raw);
  }
}
