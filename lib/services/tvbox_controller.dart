/// 设置页与 TVBox 宿主服务之间的控制器。
///
/// 集中持有 [TvBoxHost] 实例与全局状态，把「从文件安装 / 启动 / 停止 /
/// 刷新状态」四件事包装成 UI 可直接调用的方法，并统一把异常转成
/// 用户可读的中文提示（不把 PlatformException / IOException 原文甩给用户）。
///
/// 可注入 [host] 与 [installOpener]，因此设置页测试能用假实现覆盖，
/// 不必真的读写插件 ZIP 或拉起 emulator。
library;

import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/foundation.dart';

import 'tvbox_host.dart';

/// 默认的文件选择器：打开系统对话框挑 TVBox 环境插件 ZIP；取消返回 null。
Future<String?> pickTvBoxZip() async {
  const group = XTypeGroup(label: 'TVBox 环境插件', extensions: ['zip']);
  final file = await openFile(acceptedTypeGroups: [group]);
  return file?.path;
}

/// 打开系统文件选择器返回 ZIP 路径；取消返回 null。可注入以便测试。
typedef TvBoxZipOpener = Future<String?> Function();

/// 安装进度回调：(已完成, 总数)。
typedef TvBoxProgress = void Function(int done, int total);

/// 「自动启动」偏好键，设置页与启动入口共用，避免两处字面量漂移。
const tvboxAutostartKey = 'tvboxEnvAutostart';

/// 应用启动时是否应静默拉起兼容环境。纯决策，便于单测穷举各种组合。
///
/// 三个条件缺一不可：开关打开、插件已安装、当前不在运行或动作中。
/// 「失败」态允许重试——上次没起来不代表这次也不行；「未安装」由
/// [installed] 挡住，「未探测」由 [phase] 的 notInstalled 之外状态放行。
bool shouldAutostartTvBox({
  required bool enabled,
  required bool installed,
  required TvBoxPhase phase,
}) {
  if (!enabled || !installed) return false;
  switch (phase) {
    case TvBoxPhase.running:
    case TvBoxPhase.starting:
    case TvBoxPhase.stopping:
      return false;
    case TvBoxPhase.notInstalled:
    case TvBoxPhase.installed:
    case TvBoxPhase.failed:
      return true;
  }
}

class TvBoxController {
  TvBoxController({
    TvBoxHost? host,
    TvBoxZipOpener? zipOpener,
  })  : host = host ?? TvBoxHost(),
        // ignore: prefer_initializing_formals  // 参数名与私有字段名不同
        _zipOpener = zipOpener;

  final TvBoxHost host;
  final TvBoxZipOpener? _zipOpener;

  /// UI 监听这一份状态即可（父子页共享）。
  ValueListenable<TvBoxStatus?> get status => tvboxStatus;

  TvBoxStatus get current => host.status;

  /// 进入设置页时刷新一次，让状态行反映真实安装情况。
  void refresh() => host.probeInstalled();

  /// 从文件安装插件。返回用户可读的结果消息；取消返回 null。
  /// 抛出的异常由调用方按普通错误 toast 处理（这里都会转成 TvBoxHostException）。
  /// [onProgress] 透传解压进度（已完成, 总数）；[onStage] 透传非解压阶段的
  /// 文案（如准备 AVD 模板）。两者都来自后台安装 isolate，UI 线程全程不阻塞。
  Future<String?> install({
    TvBoxProgress? onProgress,
    void Function(String stage)? onStage,
  }) async {
    final path = await _zipOpener?.call();
    if (path == null || path.isEmpty) return null;
    try {
      final manifest = await host.installFromZip(
        path,
        onProgress: onProgress,
        onStage: onStage,
      );
      return 'TVBox 环境插件已安装（版本 ${manifest.version}）';
    } on TvBoxInstallCancelled {
      return '已取消安装';
    } on TvBoxHostException {
      rethrow;
    } on Object catch (e) {
      throw TvBoxHostException('安装失败：$e');
    }
  }

  /// 取消正在进行的安装。
  ///
  /// 只是置一个标志位，真正的收尾由 [TvBoxHost.installFromZip] 的轮询发现后
  /// 转成协作式退出（后台 isolate 自己关 ZIP 句柄、删暂存），所以这个方法
  /// 立刻返回、不抛异常。安装未在进行时调用无副作用。
  void cancelInstall() => host.cancelInstall();

  /// 启动环境。返回阶段提示流由 [onStage] 给出；失败抛 TvBoxHostException。
  Future<void> start({void Function(String)? onStage}) => host.start(onStage: onStage);

  /// 「打开源配置窗口」入口——这是唯一会弹出配置窗口的手动操作。
  ///
  /// 环境已在运行时只重拉配置窗口，不重走启动链路；未运行则先在后台
  /// 拉起宿主（start 不弹窗），再开窗。自动启动走 [autostartIfEnabled]，
  /// 只调 [start]，不会经过这里，所以后台启动不会弹出任何窗口。
  /// [onStage] 只在真正启动宿主时有阶段提示。
  Future<void> openWindow({void Function(String)? onStage}) async {
    if (!current.isReady) await start(onStage: onStage);
    return host.openConfigWindow();
  }

  /// 停止环境。
  Future<void> stop() => host.stop();

  /// 关闭「自动启动」开关时联动停止当前运行中的环境。
  ///
  /// 全局开关的语义是「关了就不再拉起」，用户据此也预期当前在跑的环境该停。
  /// 开启时、或环境未处于运行态时不动作；返回是否真的发起了停止，供 UI 提示。
  Future<bool> stopIfRunningWhenAutostartOff({required bool enabled}) async {
    if (enabled || !current.isReady) return false;
    await stop();
    return true;
  }

  /// 卸载插件：只删引擎，保留 AVD 与 token 中的源配置和登录信息。
  void uninstall() => host.uninstall();

  /// 应用启动后的静默自动启动：按偏好决定是否拉起环境。
  ///
  /// 只读磁盘探测安装状态，不碰 UI；失败一律吞掉只记日志，绝不弹窗
  /// 打扰用户，也不让一次环境故障挡住软件正常启动。返回是否真的发起
  /// 了启动，便于测试断言。
  Future<bool> autostartIfEnabled({bool enabled = true}) async {
    final installed = host.paths.isInstalled;
    final phase = current.phase;
    if (!shouldAutostartTvBox(
      enabled: enabled,
      installed: installed,
      phase: phase,
    )) {
      return false;
    }
    // 先同步探测，把「已安装」这一真实状态写进全局状态，状态行与后续
    // start() 都基于它；探测不启动任何进程。
    host.probeInstalled();
    try {
      await start();
      return true;
    } on Object catch (e) {
      debugPrint('TvBox autostart failed (ignored): $e');
      return false;
    }
  }
}

/// 默认单例。桌面设置页与子页共用同一实例，状态才能同步。
///
/// 首次访问即同步探测磁盘：否则首页/入口页会先按空状态显示「未安装」，
/// 直到进到详情页触碰 refresh() 才变「已安装」，看起来像状态错乱。
final TvBoxController tvboxController =
    TvBoxController(zipOpener: pickTvBoxZip)..refresh();
