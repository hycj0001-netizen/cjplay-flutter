import 'dart:io';

import 'package:flutter/services.dart';

/// [cjplay fork] iOS 文件夹选择：file_selector_ios 没有实现 getDirectoryPath，
/// 改走 Runner 原生桥 `ios/Runner/AppDelegate.swift` 里的 UIDocumentPicker
/// （UTType.folder），选完后原生会把整份文件夹复制到 App 临时目录并回传路径，
/// 交给 `importDirectory` 递归导入其中的 `.py`/`.js`/配置/猫源 bundle。
const MethodChannel _channel = MethodChannel('cjplay/folder_picker');

Future<String?> pickIosFolder() async {
  if (!Platform.isIOS) return null;
  try {
    return await _channel.invokeMethod<String>('pick');
  } on PlatformException catch (error) {
    throw Exception(error.message ?? error.code);
  } on MissingPluginException {
    throw Exception('iOS 文件夹选择器未注册（Runner 原生桥缺失）');
  }
}
