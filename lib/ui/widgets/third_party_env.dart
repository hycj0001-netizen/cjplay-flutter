/// 1.1.9「第三方环境插件配置」与「TVBox 兼容环境」两页。
///
/// 原版截图（1344×850）逐像素量取：第一页是一行入口卡 + 一段说明；第二页是
/// 两张卡片，第一张四行（含一个开关），第二张两行，各带一段说明。行内没有
/// 图标，文字左距卡片 16；分割线和带图标卡片一样从卡片左 66 起、右边距 16。
///
/// 本版在 LaiCuiBa 侧自建 TVBox 兼容环境：环境插件 ZIP 从文件导入，状态与
/// 启动/停止由 [TvBoxController] 驱动。页面视觉保持原版排版，状态值改为真实
/// 状态（未安装 / 已安装 / 启动中 / 已就绪 / 失败）。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/store_scope.dart';
import '../../core/theme.dart';
import '../../services/tvbox_controller.dart'
    show TvBoxController, tvboxController, tvboxAutostartKey;
import '../../services/tvbox_host.dart'
    show TvBoxStatus, TvBoxPhase;
import '../widgets/l10n_text.dart' show LText;
import 'remote_focusable.dart';

/// 电脑端「第三方环境插件配置」的 TVBox 兼容环境入口行；手机端原生支持
/// TVBox，整页改用安卓端的三项插件入口，不走这里。
const thirdPartyEnvEntry = 'TVBox 兼容环境';
const thirdPartyEnvSubtitle = 'jar / JS 站点与扫码登录，环境插件单独安装';
const thirdPartyEnvNote =
    'TVBox 环境插件单独下载，从文件安装一次，软件更新后继续复用。';

/// 第二页四行 + 两行 + 卸载行的逐字文案。
const tvboxPluginTitle = 'TVBox 环境插件';
const tvboxPluginSubtitle = '请使用随 Windows 版本单独提供的环境插件 ZIP';
const tvboxInstallTitle = '从文件安装环境插件';
const tvboxInstallSubtitle = '可重新安装或升级，保留源配置与登录信息';
/// 安装进行中才出现的取消行：1.6 GB 解压要几十秒到几分钟，没有出口只能干等。
const tvboxCancelInstall = '取消安装';
const tvboxAutostartTitle = '自动启动 TVBox 兼容环境';
const tvboxStatusTitle = '兼容环境状态';
const tvboxUninstall = '卸载环境插件';
const tvboxInstalled = '已安装';
const tvboxNotInstalled = '未安装';
/// 未探测到安装态时的占位符；探测在设置页初始化就完成，正常不会显示。
const tvboxStatusIdle = '--';
const tvboxFirstNote =
    '环境插件与主程序分开提供，请先下载 Windows TVBox 环境插件 ZIP，再从文件安装一次；'
    '以后更新软件无需重新下载环境，源配置和登录信息会保留。';
const tvboxOpenWindow = '打开源配置窗口';
const tvboxStop = '停止 TVBox 兼容环境';
const tvboxSecondNote =
    '源自带的原生配置、扫码登录和应用跳转会显示在配置窗口中；菜单、输入框与二维码沿用软件弹窗。'
    '停止环境会释放资源，下一次打开时会自动启动。';

/// 把环境状态映射成详情页「兼容环境状态」行右侧的短文案。
///
/// 只反映运行状态：装了没启动显示「未启动」，正在停止才是「停止中」，
/// 启动中/运行中/失败中按字面。安装与否由插件行右侧的「已安装/未安装」
/// 表达，这里不重复。这里只服务第三个详情页；前两页的入口卡一律显示
/// 插件安装态，不走本函数。
String tvboxStatusLabel(TvBoxStatus? s) {
  switch (s?.phase) {
    case TvBoxPhase.running:
      return '运行中';
    case TvBoxPhase.starting:
      return '启动中';
    case TvBoxPhase.installed:
      return '未启动';
    case TvBoxPhase.stopping:
      return '停止中';
    case TvBoxPhase.failed:
      return '失败中';
    case TvBoxPhase.notInstalled:
    case null:
      break;
  }
  return tvboxStatusIdle;
}

/// 插件行的副标题：原版显示实际版本；尚未读到版本时退回工程说明。
String tvboxPluginVersionSubtitle(TvBoxStatus? s) {
  final version = s?.version;
  return version == null || version.isEmpty
      ? tvboxPluginSubtitle
      : '版本 $version';
}

/// 插件行右侧值：只要不是未安装态，原版都显示「已安装」。
String tvboxPluginStatusLabel(TvBoxStatus? s) {
  if (s == null || s.phase == TvBoxPhase.notInstalled) {
    return tvboxNotInstalled;
  }
  return tvboxInstalled;
}

/// 是否已安装到足以显示操作行。未安装时页面只留安装入口，
/// 自动启动 / 状态 / 开窗 / 停止 / 卸载全是死操作，一律隐藏。
bool tvboxEnvHasPlugin(TvBoxStatus? s) =>
    s != null && s.phase != TvBoxPhase.notInstalled;

/// 只有真正运行中才有「停止」可做。装了没启动、启动失败都不该出现
/// 停止行——没有环境在跑却摆一个停止按钮是死操作，会误导用户。
bool tvboxEnvCanStop(TvBoxStatus? s) => s?.phase == TvBoxPhase.running;

/// 外层设置页已经包了 ListView，这里只返回要铺进去的行。
/// 状态值跟随 [controller] 的全局状态实时刷新；未传则用默认单例。
List<Widget> thirdPartyEnvRows({
  required VoidCallback onOpenDetail,
  TvBoxController? controller,
}) {
  final c = controller ?? tvboxController;
  return [
    _Card(
      child: ValueListenableBuilder<TvBoxStatus?>(
        valueListenable: c.status,
        builder: (context, status, _) => _BareRow(
          title: thirdPartyEnvEntry,
          subtitle: thirdPartyEnvSubtitle,
          value: tvboxPluginStatusLabel(status),
          onTap: onOpenDetail,
        ),
      ),
    ),
    const _Note(thirdPartyEnvNote),
  ];
}

class TvBoxEnvRows extends StatefulWidget {
  const TvBoxEnvRows({
    super.key,
    required this.onMessage,
    this.controller,
  });

  /// 用户可读消息（成功/失败/阶段）出口，通常接设置页的 toast。
  final void Function(String message) onMessage;

  /// 可注入控制器以便测试；缺省用全局单例。
  final TvBoxController? controller;

  @override
  State<TvBoxEnvRows> createState() => _TvBoxEnvRowsState();
}

class _TvBoxEnvRowsState extends State<TvBoxEnvRows> {
  late final TvBoxController _c;

  /// 安装全过程（含文件选择、解压校验、落成）防重入：1.6GB 解压期间面板
  /// 若无反馈，用户会以为没响应而反复点击，弹出多个文件框、踩踏 staging。
  bool _installing = false;
  String? _installProgress;

  /// 已经点过「取消安装」。取消是协作式的：worker 要让出事件循环才看得到
  /// 信号，一个 4 GB 的 system.img 写入期间可能几秒没反应，期间必须拦住
  /// 重复点击，否则会连发多条 cancel。
  bool _cancelling = false;

  /// 上一次安装结束的时刻。解压搬到后台 isolate 后不再卡帧，但卡顿期间
  /// 用户连点的指针事件会在恢复后成批投递；此时 [_installing] 已复位，
  /// 会立刻二次弹出文件框。用一个很短冷却窗吃掉这批积压点击。
  DateTime? _installFinishedAt;

  @override
  void initState() {
    super.initState();
    _c = widget.controller ?? tvboxController;
    _c.refresh();
  }

  Future<void> _install() async {
    if (_installing) return;
    final last = _installFinishedAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(milliseconds: 600)) {
      return;
    }
    setState(() {
      _installing = true;
      _installProgress = '正在选择文件…';
    });
    try {
      final msg = await _c.install(
        onProgress: (done, total) {
          // 已请求取消时不再让解压进度盖掉「正在取消安装…」。
          if (!mounted || _cancelling) return;
          setState(() => _installProgress = '正在解压 $done/$total…');
        },
        onStage: (stage) {
          if (!mounted || _cancelling) return;
          setState(() => _installProgress = stage);
        },
      );
      if (msg != null && mounted) widget.onMessage(msg);
    } on Object catch (e) {
      if (mounted) widget.onMessage(e.toString());
    } finally {
      _installFinishedAt = DateTime.now();
      if (mounted) {
        setState(() {
          _installing = false;
          _cancelling = false;
          _installProgress = null;
        });
      }
    }
  }

  /// 点「取消安装」：只置标志，安装自己的 finally 会收尾并给出结果文案。
  void _cancelInstall() {
    if (!_installing || _cancelling) return;
    setState(() {
      _cancelling = true;
      // 进度文案可能每秒都在被解压进度覆盖，取消后由这里钉住，免得用户
      // 以为点了没反应又要再点一次。
      _installProgress = '正在取消安装…';
    });
    _c.cancelInstall();
  }

  Future<void> _openWindow() async {
    final phase = _c.current.phase;
    if (phase == TvBoxPhase.stopping) {
      widget.onMessage('环境正在停止，请稍候');
      return;
    }
    // 启动中（多见于开机自动启动）时点开窗不拒绝：openWindow 会挂在
    // 那次 in-flight 启动上，等宿主就绪后自动开窗。先给一句反馈免得
    // 用户以为点了没反应。
    if (phase == TvBoxPhase.starting) {
      widget.onMessage('环境正在启动，就绪后会自动打开配置窗口');
    }
    try {
      await _c.openWindow(onStage: (stage) {
        if (mounted) widget.onMessage(stage);
      });
      if (mounted) widget.onMessage('源配置窗口已打开');
    } on Object catch (e) {
      if (mounted) widget.onMessage(e.toString());
    }
  }

  Future<void> _stop() async {
    if (_c.current.phase == TvBoxPhase.notInstalled) {
      widget.onMessage('兼容环境未安装');
      return;
    }
    try {
      await _c.stop();
      if (mounted) widget.onMessage('TVBox 兼容环境已停止');
    } on Object catch (e) {
      if (mounted) widget.onMessage(e.toString());
    }
  }

  void _uninstall() {
    final phase = _c.current.phase;
    if (phase == TvBoxPhase.running ||
        phase == TvBoxPhase.starting ||
        phase == TvBoxPhase.stopping) {
      widget.onMessage('请先停止 TVBox 兼容环境，再卸载插件');
      return;
    }
    _c.uninstall();
    widget.onMessage('TVBox 环境插件已卸载，源配置与登录信息已保留');
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.settings;
    final autostart = s.extra[tvboxAutostartKey] as bool? ?? true;

    return ValueListenableBuilder<TvBoxStatus?>(
      valueListenable: _c.status,
      builder: (context, status, _) {
        final installed = tvboxEnvHasPlugin(status);
        final canStop = tvboxEnvCanStop(status);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Card(
              child: Column(
                children: [
                  _BareRow(
                    title: tvboxPluginTitle,
                    subtitle: tvboxPluginVersionSubtitle(status),
                    value: tvboxPluginStatusLabel(status),
                  ),
                  const _Divider(),
                  _BareRow(
                    title: tvboxInstallTitle,
                    subtitle: _installing
                        ? (_installProgress ?? '正在准备…')
                        : tvboxInstallSubtitle,
                    value: _installing ? '安装中' : null,
                    onTap: _installing ? null : _install,
                  ),
                  // 安装期间唯一的出口：1.6 GB 解压 + 校验要几分钟，此前
                  // 只能等（点安装行也没反应），用户会以为卡住。
                  if (_installing) ...[
                    const _Divider(),
                    _BareRow(
                      title: tvboxCancelInstall,
                      subtitle: _cancelling ? '正在释放在用文件…' : null,
                      onTap: _cancelling ? null : _cancelInstall,
                    ),
                  ],
                  // 未安装时开关与状态行都是死操作/无意义信息，一并隐藏；
                  // 只有装了插件才显示这两个行。
                  if (installed) ...[
                    const _Divider(),
                    _BareRow(
                      title: tvboxAutostartTitle,
                      toggle: autostart,
                      onToggle: (value) async {
                        await store.updateSettings(
                          s.copyWith(
                            extra: {...s.extra, tvboxAutostartKey: value},
                          ),
                        );
                        // 关掉全局开关时，联动停止当前正在运行的环境，
                        // 否则用户会看到「关了还在跑」的假象。
                        final stopped = await _c
                            .stopIfRunningWhenAutostartOff(enabled: value);
                        if (stopped && mounted) {
                          widget.onMessage('已关闭自动启动，并停止兼容环境');
                        }
                      },
                    ),
                    const _Divider(),
                    _BareRow(
                      title: tvboxStatusTitle,
                      value: tvboxStatusLabel(status),
                    ),
                  ],
                ],
              ),
            ),
            const _Note(tvboxFirstNote),
            if (installed) ...[
              const SizedBox(height: 8),
              _Card(
                child: Column(
                  children: [
                    _BareRow(
                      title: tvboxOpenWindow,
                      onTap: _openWindow,
                    ),
                    // 停止只在真正运行中显示；装了没启动/启动失败都不该有
                    // 一个点了只会报错的停止按钮。running 时不做 busy 禁用。
                    if (canStop) ...[
                      const _Divider(),
                      _BareRow(
                        title: tvboxStop,
                        onTap: _stop,
                      ),
                    ],
                  ],
                ),
              ),
              const _Note(tvboxSecondNote),
              const SizedBox(height: 8),
              _Card(
                child: _BareRow(
                  title: tvboxUninstall,
                  onTap: _uninstall,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: LcbColors.card,
          borderRadius: BorderRadius.circular(LcbRadius.panel),
        ),
        child: child,
      );
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Divider(
        height: 1,
        thickness: 1,
        indent: 66,
        endIndent: 16,
        color: LcbColors.cardDivider,
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: LText(
          text,
          style: TextStyle(
            fontSize: LcbType.body,
            height: 1.55,
            color: LcbColors.settingsQuiet,
          ),
        ),
      );
}

/// 无图标的设置行：原版这页文字左距卡片 16，不是带图标行的 66。
class _BareRow extends StatelessWidget {
  const _BareRow({
    required this.title,
    this.subtitle,
    this.value,
    this.toggle,
    this.onToggle,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final bool? toggle;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      height: subtitle != null
          ? LcbMetrics.settingsRowHeight
          : LcbMetrics.settingsRowCompactHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LText(
                    title,
                    style: TextStyle(
                      fontSize: LcbType.section,
                      fontWeight: FontWeight.w600,
                      color: LcbColors.text,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    LText(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: LcbType.body,
                        color: LcbColors.settingsQuiet,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 12),
              LText(
                value!,
                style: TextStyle(
                  fontSize: LcbType.title,
                  color: LcbColors.settingsQuiet,
                ),
              ),
            ],
            if (toggle != null)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: _EnvSwitch(value: toggle!),
              )
            else if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 17,
                  color: LcbColors.settingsQuiet,
                ),
              ),
          ],
        ),
      ),
    );
    if (onTap == null && onToggle == null) return content;
    return ClickGestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggle == null
          ? onTap
          : () => onToggle!(toggle == true ? false : true),
      child: content,
    );
  }
}

/// 跟设置页其他开关同一套外观，独立一份避免跨文件依赖私有类。
class _EnvSwitch extends StatelessWidget {
  const _EnvSwitch({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        width: 50,
        height: 30,
        decoration: BoxDecoration(
          color: value ? LcbColors.primaryDim : LcbColors.switchOff,
          borderRadius: LcbRadius.pill(30),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Container(
              width: 26,
              height: 26,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
