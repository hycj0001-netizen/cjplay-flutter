import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/github_mirrors.dart';

void main() {
  const upstream = 'https://github.com/zhujinrun/LaiCuiBa/releases/download/v1/a.apk';

  test('download candidates keep upstream identical and direct last', () {
    final urls = GitHubMirrors.downloadUrls(upstream);
    expect(urls, hasLength(3));
    expect(urls[0], '${GitHubMirrors.primary}$upstream');
    expect(urls[1], '${GitHubMirrors.downloadOnly}$upstream');
    expect(urls.last, upstream);
    for (final url in urls) {
      expect(url, endsWith('/releases/download/v1/a.apk'));
    }
  });

  test('API endpoints exclude ghfast because it returns 403', () {
    const api = 'https://api.github.com/repos/zhujinrun/LaiCuiBa/releases/latest';
    final endpoints = GitHubMirrors.apiEndpoints(api);
    expect(endpoints, hasLength(2));
    expect(endpoints.first.toString(), '${GitHubMirrors.primary}$api');
    expect(endpoints.last.toString(), api);
    for (final uri in endpoints) {
      expect(uri.toString(), isNot(contains(GitHubMirrors.downloadOnly)));
    }
  });

  test('plain documents use mirrors only for GitHub hosts', () {
    const raw = 'https://raw.githubusercontent.com/YueChan/Live/main/list.m3u';
    expect(GitHubMirrors.documentUrls(raw), GitHubMirrors.downloadUrls(raw));
    expect(
      GitHubMirrors.documentUrls('http://127.0.0.1:8080/list.m3u'),
      ['http://127.0.0.1:8080/list.m3u'],
    );
  });

  test('GitHub Pages files are rewritten to the mirrored raw path', () {
    const page =
        'https://9mousaa.github.io/BetterFormatter/assets/badges/modern/resolution/4k.png';
    expect(
      GitHubMirrors.githubPagesAsset(page),
      '${GitHubMirrors.primary}https://raw.githubusercontent.com/9mousaa/BetterFormatter/main/assets/badges/modern/resolution/4k.png',
    );
    // Already-proxied and non-Pages URLs pass through unchanged.
    final proxied = GitHubMirrors.githubPagesAsset(page);
    expect(GitHubMirrors.githubPagesAsset(proxied), proxied);
    expect(
      GitHubMirrors.githubPagesAsset(upstream),
      '${GitHubMirrors.primary}$upstream',
    );
  });

  test('accelerated rewrites only GitHub hosts and is idempotent', () {
    expect(GitHubMirrors.accelerated(upstream),
        '${GitHubMirrors.primary}$upstream');
    expect(
      GitHubMirrors.accelerated(
        'https://raw.githubusercontent.com/o/r/main/a.js',
      ),
      '${GitHubMirrors.primary}https://raw.githubusercontent.com/o/r/main/a.js',
    );
    expect(GitHubMirrors.accelerated('https://example.test/a.apk'),
        'https://example.test/a.apk');
    expect(
      GitHubMirrors.accelerated('${GitHubMirrors.primary}$upstream'),
      '${GitHubMirrors.primary}$upstream',
    );
  });
}
