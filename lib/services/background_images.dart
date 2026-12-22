import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'source_import.dart' show appDataDirectory;

/// 1.1.9「自定义背景」：主区域与侧边栏各一张本机图片，外加遮挡/模糊强度。
///
/// 原版明文：「选一张图片垫在整个应用下面。只保存在本机，不随备份带走。」
/// 「左边侧边栏可以单独选一张背景图，和主区域互不影响。只保存在本机。」
/// 「遮挡：底色盖住背景图的程度，越大文字越清楚、背景越淡。模糊：数值越大越朦胧。」
///
/// 文件不进 AppSettings（备份导出它），只把文件名/强度写进独立 prefs key；
/// 图片本体复制到应用私有目录 backgrounds/，与导入字体同一套本地策略。
class BackgroundConfig {
  const BackgroundConfig({
    this.mainFile = '',
    this.sidebarFile = '',
    this.mainOverlay = 0.55,
    this.sidebarOverlay = 0.45,
    this.blur = 0,
  });

  /// 私有目录下的文件名；空表示未设置。
  final String mainFile;
  final String sidebarFile;

  /// 底色遮住背景图的程度 0..1，越大文字越清楚、背景越淡。
  final double mainOverlay;
  final double sidebarOverlay;

  /// 侧边栏背景图模糊程度 0..20。
  final double blur;

  bool get hasMain => mainFile.isNotEmpty;
  bool get hasSidebar => sidebarFile.isNotEmpty;

  BackgroundConfig copyWith({
    String? mainFile,
    String? sidebarFile,
    double? mainOverlay,
    double? sidebarOverlay,
    double? blur,
  }) =>
      BackgroundConfig(
        mainFile: mainFile ?? this.mainFile,
        sidebarFile: sidebarFile ?? this.sidebarFile,
        mainOverlay: mainOverlay ?? this.mainOverlay,
        sidebarOverlay: sidebarOverlay ?? this.sidebarOverlay,
        blur: blur ?? this.blur,
      );

  Map<String, dynamic> toJson() => {
    'mainFile': mainFile,
    'sidebarFile': sidebarFile,
    'mainOverlay': mainOverlay,
    'sidebarOverlay': sidebarOverlay,
    'blur': blur,
  };

  static BackgroundConfig fromJson(Object? raw) {
    if (raw is! Map) return const BackgroundConfig();
    // 文件名必须是纯粹 base name（String 且不含路径分隔符），
    // 防类型错或脏数据把路径指到私有目录外。
    String safe(Object? v) {
      if (v is! String || v.isEmpty || p.basename(v) != v) return '';
      return v;
    }

    final main = safe(raw['mainFile']);
    final sidebar = safe(raw['sidebarFile']);
    double num_(Object? v, double fallback, double min, double max) {
      if (v is! num) return fallback;
      return v.toDouble().clamp(min, max).toDouble();
    }

    return BackgroundConfig(
      mainFile: safe(main),
      sidebarFile: safe(sidebar),
      mainOverlay: num_(raw['mainOverlay'], 0.55, 0, 1),
      sidebarOverlay: num_(raw['sidebarOverlay'], 0.45, 0, 1),
      blur: num_(raw['blur'], 0, 0, 20),
    );
  }
}

/// 本机背景图的存储与编解码。目录/写文件都可注入，便于测试落盘而不碰真实磁盘。
class BackgroundStore {
  BackgroundStore({Directory? directoryOverride})
      : _dirOverride = directoryOverride;

  final Directory? _dirOverride;

  Directory get directory =>
      _dirOverride ?? Directory(p.join(appDataDirectory().path, 'backgrounds'));

  String pathOf(String fileName) => p.join(directory.path, fileName);

  /// 读回独立 prefs key 的配置（store 负责传原始字符串）。
  BackgroundConfig readConfig(String raw) {
    if (raw.trim().isEmpty) return const BackgroundConfig();
    try {
      return BackgroundConfig.fromJson(jsonDecode(raw));
    } catch (_) {
      return const BackgroundConfig();
    }
  }

  String encodeConfig(BackgroundConfig config) => jsonEncode(config.toJson());

  /// 把选中的图片复制进私有目录，返回存储用的文件名。
  /// [pickFileName] 注入扩展名判定，测试无需真实 source 文件。
  Future<String> importImage(
    String sourcePath, {
    required String slot,
    String? Function(String path)? pickFileName,
  }) async {
    final name = pickFileName?.call(sourcePath) ?? _fileNameFor(sourcePath, slot);
    await directory.create(recursive: true);
    final dest = File(pathOf(name));
    await File(sourcePath).copy(dest.path);
    return name;
  }

  String _fileNameFor(String sourcePath, String slot) {
    final ext = p.extension(sourcePath).toLowerCase();
    final safeExt = const {'.png', '.jpg', '.jpeg', '.webp', '.bmp'}
            .contains(ext)
        ? ext
        : '.png';
    return '$slot$safeExt';
  }

  Future<void> remove(String fileName) async {
    if (fileName.isEmpty) return;
    try {
      final file = File(pathOf(fileName));
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 私有目录文件删不掉（权限/占用）不影响配置清除。
    }
  }
}
