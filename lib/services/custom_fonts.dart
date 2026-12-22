import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'source_import.dart' show appDataDirectory;

/// 一条本机导入的字体记录。字体文件本身不进备份（原版明文「字体只保存在
/// 本机，不进备份」），这里只记录文件名 → 字体族名的映射，写进本机 prefs。
class CustomFont {
  const CustomFont({required this.family, required this.fileName});

  /// FontLoader 用的族名。用文件名（不含扩展名）保证唯一，重命名即换字体。
  final String family;
  final String fileName;

  Map<String, dynamic> toJson() => {'family': family, 'fileName': fileName};

  static CustomFont? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final family = '${raw['family'] ?? ''}';
    final fileName = '${raw['fileName'] ?? ''}';
    if (family.isEmpty || fileName.isEmpty) return null;
    return CustomFont(family: family, fileName: fileName);
  }
}

/// 字体文件不合法的真实原因，直接对应 app.so 里的原版明文。
class CustomFontException implements Exception {
  const CustomFontException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 本机自定义字体：导入 ttf/otf/ttc（≤60 MB）、运行时 FontLoader 加载、
/// 列出与删除。缺字由 Flutter 自动用系统字体补上（FontLoader 的默认行为）。
///
/// 加载函数可替换，测试无需平台通道即可验证导入/校验/持久化。
class CustomFonts {
  CustomFonts({
    Directory? directoryOverride,
    Future<void> Function(String family, String path)? loader,
  })  : _dirOverride = directoryOverride,
        _loader = loader ?? _defaultLoader;

  final Directory? _dirOverride;
  final Future<void> Function(String family, String path) _loader;

  static const maxBytes = 60 * 1024 * 1024;
  static const extensions = ['ttf', 'otf', 'ttc'];

  static Future<void> _defaultLoader(String family, String path) =>
      _AssetlessFontLoader(family).loadFromFile(path);

  Directory get directory =>
      _dirOverride ?? Directory(p.join(appDataDirectory().path, 'fonts'));

  String pathOf(CustomFont font) => p.join(directory.path, font.fileName);

  /// 从磁盘读回已保存的字体索引（本机 prefs 的 JSON 数组）。
  List<CustomFont> readIndex(String raw) {
    if (raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <CustomFont>[];
      for (final item in decoded) {
        final font = CustomFont.fromJson(item);
        if (font != null) result.add(font);
      }
      return result;
    } on FormatException {
      return const [];
    }
  }

  String encodeIndex(List<CustomFont> fonts) =>
      jsonEncode([for (final font in fonts) font.toJson()]);

  /// 校验并导入一个字体文件，返回可加载的记录。文件先写到临时名再原子改，
  /// 避免半截文件被当成可用字体。同名再导入直接覆盖（用户主动重导）。
  Future<CustomFont> importFile(String sourcePath) async {
    final source = File(sourcePath);
    if (!source.existsSync()) {
      throw const CustomFontException('无法读取这个字体文件');
    }
    final ext = p.extension(sourcePath).toLowerCase().replaceFirst('.', '');
    if (!extensions.contains(ext)) {
      throw const CustomFontException('这不是有效的字体文件');
    }
    final bytes = await source.length();
    if (bytes > maxBytes) {
      throw const CustomFontException('字体文件不能超过 60 MB');
    }
    final data = await source.readAsBytes();
    if (!_looksLikeFont(data)) {
      throw const CustomFontException('这不是有效的字体文件');
    }

    if (!directory.existsSync()) {
      await directory.create(recursive: true);
    }
    final base = p.basenameWithoutExtension(sourcePath);
    final fileName = '$base.$ext';
    final target = File(p.join(directory.path, fileName));
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(data, flush: true);
    await temp.rename(target.path);
    return CustomFont(family: base, fileName: fileName);
  }

  /// sfnt 魔数：TrueType(0x00010000 / 'true')、OpenType('OTTO')、
  /// TTC('ttcf')。只查头部，避免把一个改了扩展名的 zip 当字体。
  static bool _looksLikeFont(Uint8List bytes) {
    if (bytes.length < 4) return false;
    final sig = ascii.decode(bytes.sublist(0, 4), allowInvalid: true);
    if (sig == 'OTTO' || sig == 'ttcf' || sig == 'true') return true;
    return bytes[0] == 0 && bytes[1] == 1 && bytes[2] == 0 && bytes[3] == 0;
  }

  /// 文件是否还在。索引可能在换机/清理后指向已丢失的文件。
  bool exists(CustomFont font) => File(pathOf(font)).existsSync();

  /// 加载用户选中的字体；文件丢失时抛原版文案，让上层把它从索引清掉。
  Future<void> load(CustomFont font) async {
    if (!exists(font)) throw const CustomFontException('字体文件已丢失，长按删除');
    await _loader(font.family, pathOf(font));
  }

  /// 删除字体文件。索引的更新由上层负责（它持有 prefs）。
  Future<void> remove(CustomFont font) async {
    final file = File(pathOf(font));
    if (file.existsSync()) await file.delete();
  }
}

/// FontLoader.loadFont 在当前 Flutter 里标了 protected / visibleForTesting，
/// 但这是从本机文件注册运行时字体的唯一公开途径（load() 只认 asset）。
/// 用子类把它暴露成一个明确命名的方法，不散落 ignore 注释。
class _AssetlessFontLoader extends FontLoader {
  _AssetlessFontLoader(this.loadedFamily) : super(loadedFamily);

  final String loadedFamily;

  Future<void> loadFromFile(String path) async {
    await loadFont(File(path).readAsBytesSync(), loadedFamily);
  }
}
