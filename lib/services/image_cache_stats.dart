import 'package:flutter/painting.dart' show PaintingBinding;

import 'image_disk_cache.dart';

/// 图片缓存占用 = Flutter 进程内 imageCache + 海报磁盘缓存。
///
/// 网络海报先落到磁盘缓存（`ImageDiskCache`，对应原版 `libCachedImageData`），
/// 再以文件形式显示，所以设置页统计与清除都要同时覆盖这两层，否则「清除」
/// 后海报仍从磁盘读出，用户看不到任何变化。
class ImageCacheStats {
  final ImageDiskCache disk;

  ImageCacheStats({ImageDiskCache? disk}) : disk = disk ?? ImageDiskCache.instance;

  int get memoryBytes => PaintingBinding.instance.imageCache.currentSizeBytes;
  int get memoryCount => PaintingBinding.instance.imageCache.currentSize;

  int get diskBytes => disk.stats().bytes;
  int get diskCount => disk.stats().files;

  int get bytes => memoryBytes + diskBytes;
  int get count => memoryCount + diskCount;

  /// 清掉内存与磁盘两层，返回清理前占用的字节数用于提示。
  int clear() {
    final before = bytes;
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    disk.clear();
    return before;
  }
}
