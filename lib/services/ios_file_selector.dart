import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:file_selector_ios/file_selector_ios.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';

import 'ios_folder_picker.dart';

/// [cjplay fork] iOS 文件选择器修复。
///
/// LaiCuiBa 的调用点沿用桌面/Android 写法：
/// `XTypeGroup(label: '源文件', extensions: importableExtensions)`。
/// 但 `file_selector_ios` 0.5.3+6 只认 `uniformTypeIdentifiers`（或空组），
/// 没有 UTI 时直接抛：
///   ArgumentError: The provided type group ... should either allow all
///   files, or have a non-empty "uniformTypeIdentifiers"
/// 异常发生在 `openFiles` 内，调用点（add_source_menu.dart 的 _importFiles）
/// 没有 catch，于是点「导入文件」时文件浏览器根本不出现。
///
/// 这里在 iOS 用 FileSelectorIOS 的包装替换默认实现：凡是没给 UTI 的类型组
/// 统一补 `public.data`（Files 里可选任意数据文件；选完仍按扩展名筛选/校验），
/// 其它行为沿用官方实现。
class CjplayFileSelectorIOS extends FileSelectorIOS {
  static const List<String> _anyData = ['public.data'];

  static List<XTypeGroup>? _withUti(List<XTypeGroup>? groups) {
    if (groups == null || groups.isEmpty) {
      return const [
        XTypeGroup(label: '文件', uniformTypeIdentifiers: _anyData),
      ];
    }
    return [
      for (final g in groups)
        if (g.uniformTypeIdentifiers?.isNotEmpty ?? false)
          g
        else
          XTypeGroup(
            label: g.label ?? '文件',
            uniformTypeIdentifiers: _anyData,
          ),
    ];
  }

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) {
    return super.openFile(
      acceptedTypeGroups: _withUti(acceptedTypeGroups),
      initialDirectory: initialDirectory,
      confirmButtonText: confirmButtonText,
    );
  }

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) {
    return super.openFiles(
      acceptedTypeGroups: _withUti(acceptedTypeGroups),
      initialDirectory: initialDirectory,
      confirmButtonText: confirmButtonText,
    );
  }

  /// [cjplay fork] iOS 没有系统「选择文件夹」API（file_selector_ios 未实现
  /// getDirectoryPath，调用会抛 UnimplementedError）。这里接到原生
  /// `cjplay/folder_picker`（UIDocumentPickerViewController 选文件夹，
  /// 在安全作用域内复制到 App 临时目录后返回本地路径），任何走
  /// `getDirectoryPath` / `getDirectoryPathWithOptions` 的导入入口在 iOS
  /// 都能弹出选择器。
  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) => pickIosFolder();

  @override
  Future<String?> getDirectoryPathWithOptions(FileDialogOptions options) =>
      pickIosFolder();

  /// [cjplay fork] iOS 沙盒里没有桌面式「另存为」对话框（默认
  /// getSaveLocation → getSavePath 抛 UnimplementedError，备份导出/源资源包
  /// 导出会直接失败）。保存到 App 的 Documents 目录：Info.plist 已开
  /// `UIFileSharingEnabled` 与 `LSSupportsOpeningDocumentsInPlace`，可在系统
  /// 「文件」App 的「我的 iPhone → cjplay」里看到，也能再用导入入口选回来。
  /// 同名文件不覆盖，自动追加 ` (1)`、` (2)`…。
  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    final base = Directory.systemTemp.parent.path;
    final dir = Directory(p.join(base, 'Documents'));
    try {
      await dir.create(recursive: true);
    } on Object {
      // 目录已存在或创建失败都继续：失败时由调用方写文件时给出错误。
    }
    var name = (options.suggestedName ?? '').trim();
    name = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    if (name.isEmpty || name == '.' || name == '..') {
      name = 'cjplay-export';
    }
    final ext = p.extension(name);
    final stem = ext.isEmpty ? name : name.substring(0, name.length - ext.length);
    var candidate = name;
    var n = 1;
    while (File(p.join(dir.path, candidate)).existsSync()) {
      candidate = '$stem ($n)$ext';
      n++;
    }
    return FileSaveLocation(p.join(dir.path, candidate));
  }
}

/// 在 iOS 上安装文件选择器修复（在 `main()` 一开始调用；Idempotent）。
void installCjplayIosFileSelector() {
  if (!Platform.isIOS) return;
  if (FileSelectorPlatform.instance is CjplayFileSelectorIOS) return;
  FileSelectorPlatform.instance = CjplayFileSelectorIOS();
}
