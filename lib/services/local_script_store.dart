import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

String _trimTrailingSlash(String path) {
  final normalized = path.replaceAll(r'\', '/');
  return normalized.length > 1 && normalized.endsWith('/')
      ? normalized.substring(0, normalized.length - 1)
      : normalized;
}

/// 全应用唯一的数据目录定义。
///
/// Windows 落在 `%APPDATA%/LaiCuiBa/LaiCuiBa`，和 preferences 文件同目录。
/// Android 上 Flutter 把 Dart 的 `Directory.current` 设为应用私有的 `files`
/// 目录（不是 native 进程的 cwd），所以算出 `files/.config/lai_cui_ba`——
/// 可写、升级不会清，背景图 / 图标包 / ZIP 导入 / 图片缓存一直用它。
/// 桌面 Linux/macOS 保持 XDG 约定不变。
///
/// py/js 本地副本、cat bundle 和上面那批用户数据都收敛到这里；[appDataRoot]
/// 是它的字符串视图，供运行时拼接路径用。两套定义漂移正是上次 py 源丢失的
/// 根因，这里只留一份。
Directory appDataDirectory() {
  // [cjplay fork] iOS：沙盒内固定写到 <container>/Library/Application Support/lai_cui_ba。
  // iOS 的 HOME 环境变量不保证存在（为空时旧逻辑会落到只读 bundle / `/.config`），
  // 导入本地 .py 的第一步 stageLocalScript 写副本就会抛 PathAccessException。
  // Directory.systemTemp 在 iOS 恒为 <container>/tmp，取其父目录即可拿到可写容器根。
  if (Platform.isIOS) {
    final base = Directory.systemTemp.parent.path;
    return Directory('$base${Platform.pathSeparator}Library'
        '${Platform.pathSeparator}Application Support${Platform.pathSeparator}lai_cui_ba');
  }
  return Directory(
    resolveDataDirectory(
      isAndroid: Platform.isAndroid,
      isWindows: Platform.isWindows,
      currentDirectory: Directory.current.path,
      appData: Platform.environment['APPDATA'],
      xdgConfigHome: Platform.environment['XDG_CONFIG_HOME'],
      home: Platform.environment['HOME'],
      systemTemp: Directory.systemTemp.path,
      separator: Platform.pathSeparator,
    ),
  );
}

/// Android 上应用私有 `files` 目录：`appDataDirectory` 与启动自检的**唯一**来源。
///
/// 进程的 cwd 在这里不可信：MuMu 等模拟器上 `Directory.current` 是分区根 `/`，
/// 直接拼数据根会得到 `//.config/lai_cui_ba`——根分区只读，所有落盘当场失败
/// （现象是每张海报一条 `Creation failed ... Read-only file system`）。
///
/// `Directory.systemTemp` 由系统注入，恒为应用私有 `cache` 目录，取它的父目录
/// 再换 `files` 才是稳定答案：`/data/user/0/<pkg>/cache` →
/// `/data/user/0/<pkg>/files`。cwd 只在 systemTemp 不可辨认时兜底，避免把
/// `/data/local/tmp` 这类宿主目录当成应用目录。
///
/// 两条路算出来的都是 `files`，所以真机上已有数据（`files/.config/lai_cui_ba`）
/// 不会被搬到新位置，不需要迁移。
String androidAppFilesDir({
  required String currentDirectory,
  String? systemTemp,
  String separator = '/',
}) {
  final fromTemp = _filesDirFromSystemTemp(systemTemp, separator);
  if (fromTemp != null) return fromTemp;
  final cwd = _trimTrailingSlash(currentDirectory.replaceAll(r'\', '/'));
  if (cwd.isNotEmpty && cwd != '/') return cwd;
  // 两条路都不可用：原样交回去，让 [dataRootPlacementProblem] 在启动时报出来。
  return currentDirectory;
}

/// 从 `systemTemp` 反推应用私有 `files`：父目录必须是包的数据目录。
///
/// 只认 `/data/user/<n>/<pkg>` 与 `/data/data/<pkg>` 两种形态。其它取值（例如
/// 调试时把 TMPDIR 指到 `/data/local/tmp`）推导出来的不是应用目录，宁可不要。
String? _filesDirFromSystemTemp(String? systemTemp, String separator) {
  if (systemTemp == null) return null;
  final temp = _trimTrailingSlash(systemTemp.replaceAll(r'\', '/'));
  final slash = temp.lastIndexOf('/');
  if (slash <= 0) return null;
  final parent = temp.substring(0, slash);
  final isAppDataDir = RegExp(
    r'^/data/(user/[0-9]+|data)/[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$',
  ).hasMatch(parent);
  return isAppDataDir ? '$parent${separator}files' : null;
}

/// [appDataDirectory] 的纯函数形态：平台因子与环境变量全部由参数注入。
///
/// Android 走**显式**分支 `files/.config/lai_cui_ba`。拆出来之前这一支是隐含
/// 成立的——`HOME` 在 Android 上为空，于是回落到 `Directory.current`，而引擎
/// 恰好把 cwd 设成应用私有的 `files`。隐含依赖的风险是：cwd 并不总是 `files`
/// （模拟器上就是 `/`），数据会静默写到不可写的目录，现象要等用户丢源才暴露。
/// base 由 [androidAppFilesDir] 解析，这条链再由 [dataRootPlacementProblem]
/// 在启动时自检。
///
/// 拆成纯函数也让 Android 分支能在桌面单测里被验证：测试进程里
/// `Platform.isAndroid` 恒为 false，注入之后才覆盖得到。
String resolveDataDirectory({
  required bool isAndroid,
  required bool isWindows,
  required String currentDirectory,
  required String? appData,
  required String? xdgConfigHome,
  required String? home,
  String? systemTemp,
  required String separator,
}) {
  if (isAndroid) {
    final base = androidAppFilesDir(
      currentDirectory: currentDirectory,
      systemTemp: systemTemp,
      separator: separator,
    );
    return '$base$separator.config${separator}lai_cui_ba';
  }
  if (isWindows) {
    return '${appData ?? currentDirectory}'
        '${separator}LaiCuiBa${separator}LaiCuiBa';
  }
  final config =
      xdgConfigHome ?? '${home ?? currentDirectory}$separator.config';
  return '$config${separator}lai_cui_ba';
}

/// 启动自检：Android 上数据根必须落在应用私有 `files` 目录之下。
///
/// 这是数据安全的不变式，不是可有可无的断言：数据根跑到私有目录外面，要么
/// 写不进去（每次启动都从头开始），要么落在升级会被清的位置——正是上次 py/js
/// 源丢失的形态。返回 null 表示正常，否则返回可直接进日志的说明。
///
/// 非 Android 平台没有这条约束，恒为 null：Windows 用 `%APPDATA%`，桌面用
/// XDG，本来就在应用私有目录之外，那是它们各自的约定。
String? dataRootPlacementProblem({
  required bool isAndroid,
  required String dataRoot,
  required String currentDirectory,
  String? systemTemp,
}) {
  if (!isAndroid) return null;
  final root = _trimTrailingSlash(dataRoot.replaceAll(r'\', '/'));
  // base 必须和 [appDataDirectory] 走同一条解析：cwd 在模拟器上是 `/`，拿它
  // 直接比会把正确的数据根判成「在外面」，反而屏蔽掉真正的错误。
  final base = _trimTrailingSlash(
    androidAppFilesDir(
      currentDirectory: currentDirectory,
      systemTemp: systemTemp,
    ).replaceAll(r'\', '/'),
  );
  if (base.isEmpty) {
    return 'data root "$root": Directory.current is empty on Android';
  }
  // 分区根不能当私有目录：`'$base/'` 会退化成 `//`，把拼错的 `//.config/...`
  // 误判成「在里面」——这正是模拟器上错误刷屏却一句告警都没有的原因。
  if (base == '/') {
    return 'data root "$root": Directory.current is the filesystem root';
  }
  if (root == base || root.startsWith('$base/')) return null;
  return 'data root "$root" is outside the app-private files dir "$base"';
}

/// 数据根目录字符串，和 `main.dart` 里传给各运行时的 `dataRoot` 完全一致。
String appDataRoot() => appDataDirectory().path;

/// 上一版修复曾把 Android 数据根放在 `files/lcb_data`。真机核查发现
/// [appDataDirectory] 算出的 `files/.config/lai_cui_ba` 同样在应用私有
/// `files` 下、升级不会清，且已有真实数据在用，于是把数据根统一过去。
/// 本函数只剩一个用途：定位这批中间数据做一次性迁移，不再作为写入目标。
///
/// 拆成纯函数是为了让路径规则能在桌面单测里被验证（测试进程里
/// `Platform.isAndroid` 恒为 false）。
String androidDataRootFromSystemTemp(String systemTempPath) {
  final temp = _trimTrailingSlash(systemTempPath);
  final slash = temp.lastIndexOf('/');
  final appDir = slash >= 0 ? temp.substring(0, slash) : temp;
  return '$appDir/files/lcb_data';
}

/// 更早版本 Android 实际使用的数据目录（`code_cache/lcb_data`），系统升级会
/// 清空它——用户 py/js 源丢失就是这里被清。仅用于一次性迁移，不再写入。
String legacyAndroidDataRootFromSystemTemp(String systemTempPath) =>
    '${_trimTrailingSlash(systemTempPath)}/lcb_data';

/// 本地脚本副本的存放目录。
///
/// 用 `pysrc/local` 而不是 `pysrc` 根：后者是 `ScriptRuntime` 给**远程**源
/// 按 URL md5 命名的下载缓存（见 `script_runtime.dart`），本地副本混进去既
/// 容易撞名，也会让「哪些是用户导入的文件」说不清。
Directory localScriptDirectory() =>
    Directory('${appDataRoot()}${Platform.pathSeparator}pysrc'
        '${Platform.pathSeparator}local');

/// 是否是需要落一份副本到本地的脚本路径。
///
/// 必须是本地文件（不是 http 订阅地址）且文件确实存在——远程 `.py` 由
/// `ScriptRuntime` 自己下载缓存，不归这里管；已不存在的文件复制只会报错。
bool isStagedLocalScript(String url) {
  final address = url.trim();
  if (address.isEmpty) return false;
  final lower = address.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return false;
  }
  if (!lower.endsWith('.py') && !lower.endsWith('.js')) return false;
  return File(address).existsSync();
}

/// 本地脚本副本的结果：新路径 + 是否真的产生了副本。
class StagedScript {
  const StagedScript(this.path, this.copied);

  /// 副本路径；复制失败时是原路径。
  final String path;

  /// 是否新建/覆盖了副本，供调用方决定要不要写回落盘。
  final bool copied;
}

/// 把一个本地 `.py` / `.js` 文件复制进数据目录，返回应用应写入配置的路径。
///
/// 目标是「源在桌面，删了就没了」的反面：导入后 App 有自己的副本，配置指向
/// 副本，桌面原文件不再被运行时读取。副本名由**源路径** hash 加原文件名构成
/// （`影探4K_a1b2c3d4.py`）：同一路径无论内容怎么改都落到同一个文件，重新导入
/// 即更新那一份；不同目录的同名文件也不会互相覆盖。可读性来自 basename，
/// 唯一性来自路径 hash。
///
/// 反复导入是幂等的：内容一致时不重写、不算变化；内容变了才覆盖。
/// [directory] 只给测试注入临时目录，生产走 [localScriptDirectory]。
Future<StagedScript> stageLocalScript(
  String sourcePath, {
  Directory? directory,
}) async {
  final address = sourcePath.trim();
  if (!isStagedLocalScript(address)) {
    return StagedScript(address, false);
  }
  final source = File(address);
  final bytes = await source.readAsBytes();
  final contentHash = md5.convert(bytes).toString();

  final base = p.basename(address);
  final stem = p.basenameWithoutExtension(base);
  final ext = p.extension(base);
  final pathHash = md5.convert(utf8.encode(address)).toString();
  final target = File(
    p.join((directory ?? localScriptDirectory()).path,
        '${stem}_${pathHash.substring(0, 8)}$ext'),
  );
  if (target.existsSync() &&
      md5.convert(await target.readAsBytes()).toString() == contentHash) {
    return StagedScript(target.path, false);
  }
  await target.parent.create(recursive: true);
  await target.writeAsBytes(bytes, flush: true);
  return StagedScript(target.path, true);
}
