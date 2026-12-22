import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/badge_images.dart';
import 'package:lai_cui_ba/services/badge_rule.dart';
import 'package:lai_cui_ba/services/github_mirrors.dart';

String _url(String path) =>
    GitHubMirrors.githubPagesAsset('$badgePackBaseUrl/$path');

Map<String, String?> _urls(String title) {
  final badges = BadgeRule.badgesOf(title);
  final present = badges.map((b) => b.slug).toSet();
  return {
    for (final b in badges)
      b.slug: badgeImageUrl(b, presentSlugs: present),
  };
}

void main() {
  test('内置徽章包沿用 1.1.9 的远程 PNG 地址', () {
    expect(
      badgePackBaseUrl,
      'https://9mousaa.github.io/BetterFormatter/assets/badges/modern',
    );
    final urls = _urls('WEB-DL 4K HDR10 720p Dolby Vision 5.1');
    expect(urls['uhd'], _url('resolution/4k.png'));
    expect(urls['hdr10'], _url('visual/hdr10.png'));
    expect(urls['dolbyVision'], _url('visual/dolby-vision.png'));
    expect(urls['ch51'], _url('channels/5.1.png'));
    // 来源类在内置包里没有图，和原版预览一致。
    expect(urls['webdl'], isNull);
  });

  test('Dolby Digital+ Atmos 用一张组合图，不再拆两张', () {
    final urls = _urls('4K Dolby Vision Dolby Digital+ Atmos 5.1');
    expect(
      urls['atmos'],
      _url('audio/dolby-digital-plus-atmos.png'),
    );
    expect(urls['ddp'], isNull);
    expect(urls['dolbyDigital'], isNull);
    expect(urls['ch51'], isNotNull);
  });

  test('Dolby TrueHD Atmos 也合成一张图', () {
    final urls = _urls('4K HDR10 Dolby TrueHD Atmos 7.1');
    expect(urls['atmos'], _url('audio/dolby-truehd-atmos.png'));
    expect(urls['truehd'], isNull);
    expect(urls['ch71'], isNotNull);
  });

  test('单独 Atmos 不用组合图', () {
    final urls = _urls('x Atmos.mkv');
    expect(urls['atmos'], _url('audio/dolby-atmos.png'));
  });
}
