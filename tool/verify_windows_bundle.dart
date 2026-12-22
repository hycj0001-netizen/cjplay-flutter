#!/usr/bin/env dart
// 校验 Windows 产物自洽：exe 在、宿主 apk 跟着进包、且与 `assets/` 里那份
// 逐字节相同。
//
// 为什么要单独校验：`windows/CMakeLists.txt` 在缺 `assets/tvbox-host.apk` 时
// 只 `message(WARNING)`，照样产出一个没有宿主的包——装到用户机上、等第一次
// 解析 `csp_*` 源才失败。构建期在这里把它变成硬失败。
//
// 用法：dart run tool/verify_windows_bundle.dart [产物目录]
import 'dart:io';

/// `cmake --install` 的落点是 `<build>/windows/x64/runner/Release`。
const _defaultBundle = 'build/windows/x64/runner/Release';
const _sourceApk = 'assets/tvbox-host.apk';

void main(List<String> args) {
  final bundle = args.isEmpty ? _defaultBundle : args.first;
  final problems = <String>[];

  final exe = File('$bundle/LaiCuiBa.exe');
  if (!exe.existsSync()) {
    problems.add('缺少可执行文件：${exe.path}');
  } else if (exe.lengthSync() < 1024) {
    problems.add('可执行文件异常小（${exe.lengthSync()} 字节）：${exe.path}');
  }

  final source = File(_sourceApk);
  final shipped = File('$bundle/data/tvbox-host.apk');
  if (!source.existsSync()) {
    problems.add('仓库里缺少宿主 apk：$_sourceApk');
  } else if (!shipped.existsSync()) {
    problems.add(
      '产物里没有宿主 apk：${shipped.path}\n'
      '  CMake install 只在该文件缺失时 WARNING，不会中断构建，所以这版包'
      '装上去跑不了 csp_* 源。',
    );
  } else {
    final diff = _firstDifference(source, shipped);
    if (diff != null) problems.add('宿主 apk 与 $_sourceApk 不一致：$diff');
  }

  if (problems.isEmpty) {
    final mb = (shipped.lengthSync() / 1024 / 1024).toStringAsFixed(1);
    stdout.writeln('ok: $bundle（宿主 apk ${shipped.path}，$mb MB）');
    return;
  }
  stderr.writeln('产物校验失败：');
  for (final p in problems) {
    stderr.writeln('  - $p');
  }
  exitCode = 1;
}

/// 逐块比较，避免为两个 18 MB 的文件各读满一份内存。
String? _firstDifference(File a, File b) {
  final la = a.lengthSync();
  final lb = b.lengthSync();
  if (la != lb) return '长度不同（${a.path}=$la，${b.path}=$lb）';
  const chunk = 256 * 1024;
  final ra = a.openSync();
  final rb = b.openSync();
  try {
    var offset = 0;
    while (offset < la) {
      final left = ra.readSync(chunk);
      final right = rb.readSync(chunk);
      if (left.length != right.length) return '偏移 $offset 处读取长度不同';
      for (var i = 0; i < left.length; i++) {
        if (left[i] != right[i]) return '偏移 ${offset + i} 处字节不同';
      }
      offset += left.length;
      if (left.isEmpty) return '偏移 $offset 处提前读到文件尾';
    }
    return null;
  } finally {
    ra.closeSync();
    rb.closeSync();
  }
}
