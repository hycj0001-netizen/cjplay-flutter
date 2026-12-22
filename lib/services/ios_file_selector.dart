import 'dart:io';

import 'package:file_selector_ios/file_selector_ios.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';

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
}

/// 在 iOS 上安装文件选择器修复（在 `main()` 一开始调用；Idempotent）。
void installCjplayIosFileSelector() {
  if (!Platform.isIOS) return;
  if (FileSelectorPlatform.instance is CjplayFileSelectorIOS) return;
  FileSelectorPlatform.instance = CjplayFileSelectorIOS();
}
