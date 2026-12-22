/// 1.1.9 内置徽章包的图片映射。
///
/// 原版 `app.so` 里写着内置包的基座地址
/// `https://9mousaa.github.io/BetterFormatter/assets/badges/modern`，规格徽章
/// 不是用文字胶囊画的，而是按识别结果取一张深灰圆角底、白字的 PNG。仓库里
/// 还有 modern/legacy 两套主题与 resolution / visual / audio / channels 等
/// 分类；这里只复刻截图里 modern 主题真正用到的那几枚。
///
/// 保持远程 URL 而不是把第三方图片拷进 assets：和原版行为一致，也不在没有
/// 明确 License 的情况下重新分发图片。断网或加载失败由渲染层回退到文字
/// 胶囊，识别结果本身仍然是真实数据。
library;

import 'badge_rule.dart' show MediaBadge;
import 'github_mirrors.dart';

/// 1.1.9 `app.so` 中的内置徽章包地址。
const badgePackBaseUrl =
    'https://9mousaa.github.io/BetterFormatter/assets/badges/modern';

const _paths = <String, String>{
  'uhd': 'resolution/4k.png',
  'q1080': 'resolution/1080p.png',
  'q720': 'resolution/720p.png',
  'dolbyVision': 'visual/dolby-vision.png',
  'hdr10plus': 'visual/hdr10-plus.png',
  'hdr10': 'visual/hdr10.png',
  'hdr': 'visual/hdr.png',
  'imax': 'visual/imax.png',
  'ddp': 'audio/dolby-digital-plus.png',
  'dolbyDigital': 'audio/dolby-digital.png',
  'truehd': 'audio/dolby-truehd.png',
  'atmos': 'audio/dolby-atmos.png',
  'dts': 'audio/dts.png',
  'dtshd': 'audio/dts-hd.png',
  'dtsx': 'audio/dts-x.png',
  'ch51': 'channels/5.1.png',
  'ch61': 'channels/6.1.png',
  'ch71': 'channels/7.1.png',
};

/// Pages 的 `github.io` 域名走不了我们的镜像（实测 404/403），同一份文件在
/// 仓库 raw 地址上；镜像前缀统一由 [GitHubMirrors] 登记，这里不写死代理。
String _url(String path) =>
    GitHubMirrors.githubPagesAsset('$badgePackBaseUrl/$path');

/// 这枚规格在内置包里有没有图片；有就返回远程 URL。
///
/// [presentSlugs] 是同一条片名里识别出的全部规格：Atmos 与 Dolby Digital+ /
/// TrueHD 同时出现时，原版用一张组合图，不再分别画两张。
String? badgeImageUrl(
  MediaBadge badge, {
  required Set<String> presentSlugs,
}) {
  if (badge.slug == 'atmos') {
    if (presentSlugs.contains('ddp') || presentSlugs.contains('dolbyDigital')) {
      return _url('audio/dolby-digital-plus-atmos.png');
    }
    if (presentSlugs.contains('truehd')) {
      return _url('audio/dolby-truehd-atmos.png');
    }
  }
  // 组合图已经画过这三枚，不再单独出图，避免同一规格出现两次。
  if (presentSlugs.contains('atmos') &&
      (badge.slug == 'ddp' ||
          badge.slug == 'dolbyDigital' ||
          badge.slug == 'truehd')) {
    return null;
  }
  final path = _paths[badge.slug];
  return path == null ? null : _url(path);
}
