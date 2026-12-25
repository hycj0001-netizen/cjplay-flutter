import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        DeviceOrientation,
        LogicalKeyboardKey,
        SystemChrome,
        SystemUiMode;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/platform_info.dart';
import '../../core/theme.dart';
import '../../core/store_scope.dart';
import '../../models/models.dart';
import '../../services/ai/ai_repair.dart';
import '../../services/ai/playback_diagnose.dart';
import '../../services/ai/subtitle_translate.dart';
import '../../services/cast/dlna.dart';
import '../../services/awake.dart';
import '../../services/danmaku/danmaku_api.dart';
import '../../services/danmaku/source_danmaku.dart';
import '../../services/hls_clean_proxy.dart';
import '../../services/playback_clock.dart';
import '../../services/picture.dart';
import '../../services/player_info.dart';
import '../../services/player/boss_key.dart';
import '../../services/player/gesture_position.dart';
import '../../services/player/keyboard_shortcuts.dart';
import '../../services/player/mpv_config.dart';
import '../../services/player/playback_log_store.dart';
import '../../services/player/subtitle_file.dart';
import '../../services/player/volume_step.dart';
import '../../services/skip_rule.dart';
import '../../services/subtitle/sites.dart';
import '../../services/track_choice.dart';
import '../../services/track_map.dart';
import '../../services/video_codec_guard.dart';
import '../../services/watch_activity_store.dart';
import '../cat_panel_launcher.dart' show openCatPanel;
import '../widgets/skip_panel.dart';
import '../widgets/cast_sheet.dart';
import '../widgets/danmaku_panel.dart';
import '../widgets/info_panel.dart';
import '../widgets/choice_dialog.dart' show showLcbChoiceDialog;
import '../widgets/comments_dialog.dart';
import '../widgets/kernel_dialog.dart';
import '../widgets/subtitle_search_dialog.dart';
import '../widgets/subtitle_style.dart';
import '../widgets/track_panel.dart';
import '../widgets/picture_panel.dart';
import '../widgets/picture_gesture_area.dart';
import '../widgets/media_badges.dart';
import '../widgets/danmaku_layer.dart';
import '../widgets/player_info_overlay.dart';
import '../widgets/aspect_panel.dart';
import '../widgets/player_bar.dart';
import '../widgets/rate_panel.dart';
import '../widgets/shell_bottom_nav.dart';
import '../widgets/episode_panel.dart';
import '../widgets/playback_diagnose_sheet.dart';
import '../widgets/playback_error_overlay.dart';
import '../widgets/subtitle_panel.dart';
import 'package:lai_cui_ba/ui/widgets/remote_dialog_scope.dart';
import '../widgets/remote_focusable.dart';

/// 窗口管理（最小化 / 最大化 / 全屏 / 小窗 / 关闭）是桌面专属能力，
/// `window_manager` 在 Android/iOS/Web 没有 MethodChannel 实现，调用会抛
/// MissingPluginException。改为从 [detectLcbPlatform] 的能力白名单派生，
/// 取代旧的 `!Platform.isAndroid`——后者把 iOS/Web 也当桌面。函数保留，
/// 便于在 widget 测试里注入平台验证不触碰窗口接口。
bool playerDesktopWindowing() => detectLcbPlatform().windowManagement;

/// 全屏的平台分派：桌面改窗口边框，Android 隐藏系统栏。抽出来是为了在
/// 没有 libmpv / 没有窗口通道的测试里，用 spy 证明 Android 分支不会去调
/// `windowManager`（它在 Android 上会抛 MissingPluginException）。
Future<void> dispatchFullScreen({
  required bool desktop,
  required bool next,
  required Future<void> Function(bool) onDesktop,
  required Future<void> Function(bool) onAndroid,
}) => desktop ? onDesktop(next) : onAndroid(next);

/// Android's fullscreen button must actually rotate to landscape: hiding the
/// status bars alone leaves a portrait screen with huge black bars. Desktop
/// keeps its own window geometry and must never be rotation-locked.
Future<void> applyPlayerOrientation({
  required bool desktop,
  required bool fullScreen,
  required Future<void> Function(List<DeviceOrientation>) apply,
}) {
  if (desktop) return Future.value();
  return apply(
    fullScreen
        ? const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]
        : const [DeviceOrientation.portraitUp],
  );
}

/// Esc 在播放页的层级：面板在前、播放页在后。与 Android/TV 系统返回键
/// 统一「先关最上层」的直觉，但不复用 shell 的返回回调（它由 PopScope 管）。
enum PlayerEscapeTarget { panel, player }

PlayerEscapeTarget playerEscapeTarget({required bool panelOpen}) =>
    panelOpen ? PlayerEscapeTarget.panel : PlayerEscapeTarget.player;

/// 弹幕的初始状态只由设置页的「默认显示弹幕」决定。
/// 抽成顶层函数是为了在没有 libmpv 的测试环境里也能验证这条接线。
bool initialDanmakuOn(bool configured) => configured;

/// 底栏弹幕按钮的切换决策。
///
/// 关掉一定写回 false——用户下次进播放页不该再看到高亮的弹幕按钮。想开时若
/// 内置源缺凭据就拦住，既不改本地也不写回（不发注定 401 的请求）。抽成顶层
/// 函数是为了在没有 libmpv 的测试环境里验证「关→写回」这条接线。
enum DanmakuToggleOutcome { turnOn, turnOff, blocked }

extension DanmakuToggleOutcomeX on DanmakuToggleOutcome {
  bool get shouldPersist => this != DanmakuToggleOutcome.blocked;
  bool get persistedValue => this == DanmakuToggleOutcome.turnOn;
}

DanmakuToggleOutcome danmakuToggleOutcome({
  required bool current,
  required Iterable<DanmakuSource> sources,
}) {
  final next = !current;
  if (next && danmakuSourcesNeedCredentials(sources)) {
    return DanmakuToggleOutcome.blocked;
  }
  return next
      ? DanmakuToggleOutcome.turnOn
      : DanmakuToggleOutcome.turnOff;
}

/// 开播前写给 mpv 的内核属性。抽成顶层纯函数，是为了在没有 libmpv 的测试
/// 环境里就能验证每个值都是干净的数字/枚举串——Dart 的 `$x.y` 只插值 x，
/// `.y` 会变成普通文本（实测把 widget 描述串传给 demuxer-readahead-secs，
/// mpv 直接报「must be a floating point number」），所以这里先把属性读成局部
/// 变量再插值，不走 `$widget.x` 这种写法。
///
/// 刻意不写 `vo`：media_kit 的 VideoController 用 `vo=libmpv` 把画面画进
/// Flutter Texture；一旦在此覆盖成 gpu/gpu-next，libmpv 就脱离 texture 自己
/// 开原生窗口（标题 `package:media_kit`），画面从 App 里飞出去变成独立窗口。
Map<String, String> mpvKernelProps({
  required int maxBufferMB,
  required int maxBufferSeconds,
}) {
  return {
    'demuxer-max-bytes': '${maxBufferMB * 1024 * 1024}',
    'demuxer-readahead-secs': '$maxBufferSeconds',
  };
}

/// 播放页 — 全屏视频播放。
///
/// Renders the video through media_kit's libmpv backend and paints a minimal
/// control bar on top: play/pause, a draggable seek bar with the position and
/// duration, a rate picker and a volume slider. The controls fade away while
/// playing and reappear on hover or click.
///
/// The URL is resolved *before* this page opens (see [PlayerPage.open]): the
/// caller hands in a concrete [url] from the detail's [MediaItem.playLines] or
/// from the source's `play` action, so this page stays a pure renderer with no
/// knowledge of the spider.
///
/// Every seek goes through a [PlaybackClock]: the bar cannot be dragged before
/// the duration is known, a resume position is checked against the real
/// duration before it is replayed, and the final position is only persisted
/// when the session's timeline never changed under it.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.title,
    required this.url,
    this.isLive = false,
    this.subtitle,
    this.quality,
    this.badgeItem,
    this.headers = const {},
    this.customUserAgent = '',
    this.preloadFile,
    this.episodes = const [],
    this.episodeIndex,
    this.openEpisodePanel = false,
    this.resume,
    this.skipGlobal = SkipRule.none,
    this.skipOverride = SkipOverride.none,
    this.skipEnabled = true,
    this.onSkip,
    this.initialVolume = 100,
    this.initialRate = 1.0,
    this.longPressRate = 2.0,
    this.gesturePosition = 'volumeLeft',
    this.verticalEpisodeSwitch = false,
    this.twoFingerEpisodeSwitch = false,
    this.aspectFit = 'fit',
    this.pictureAdjust = PictureAdjust.none,
    this.onAspectFit,
    this.onPictureAdjust,
    this.infoFields = const [],
    this.miniProgress = false,
    this.infoPositions = const {},
    this.onInfoPositionsChanged,
    this.onMiniProgressChanged,
    this.subtitlePref = SubtitlePref.auto,
    this.subtitlePriority = 'follow',
    this.subtitleSize = LcbSubtitleStyle.standard,
    this.secondarySubtitle = SecondarySubtitle.off,
    this.initialSubtitleFile,
    this.danmakuSources = const [],
    this.danmakuEnabled = false,
    this.danmakuBlockTop = false,
    this.danmakuBlockBottom = false,
    this.onDanmakuChanged,
    this.onDanmakuBlockTop,
    this.onDanmakuBlockBottom,
    this.buttonsIcon = false,
    this.buttonLayout = PlayerButtonLayout.defaults,
    this.decoderMode = 'hardware',
    this.codecKey,
    this.codecLabel,
    this.codecDegraded = false,
    this.codecDegradedNotice = false,
    this.onPlaybackStart,
    this.onPlaybackEnd,
    this.mpvConfig = '',
    this.mpvMaxBufferMB = 400,
    this.mpvMaxBufferSeconds = 300,
    this.mpvRenderer = 'gpu',
    this.onDecoderModeChanged,
    this.autoSwitchSource = false,
    this.onAutoSwitchLine,
    this.onIntroEnd,
    this.onOutroLength,
    this.aiConfig,
    this.danmakuService,
    this.lines = const [],
    this.lineIndex = 0,
    this.trackKey,
    this.trackPrefs = TrackPrefs.empty,
    this.onLine,
    this.onTrackPrefs,
    this.onEpisode,
    this.onClose,
    this.onProgress,
    this.onPrefs,
    this.onOutro,
    this.onFinished,
    this.onDurationChanged,
    this.onSubtitleFile,
    this.preloadNotice,
    this.awake,
    this.bossKey,
    this.onBossKey,
    this.bossActivator,
    this.miniWindowKey,
  });

  /// Title shown in the top bar.
  final String title;

  /// The playable URL (m3u8 / mp4 / …) handed to the player.
  final String url;

  /// 直播频道：源给的是频道 id，播放器拿到的是实时流，没有可拖动的时间轴。
  /// 进度条、续播、片头片尾和观看历史都按这个标志关掉。
  final bool isLive;

  /// Secondary line under the title, e.g. the site or line name.
  final String? subtitle;

  /// The record being played, for规格徽章. Null when playback starts from a
  /// bare URL with no media record attached.
  final MediaItem? badgeItem;

  /// Quality label the source reports (the catvod `vod_remarks` field), e.g.
  /// `1080P` / `高清`. Shown in the top-left subtitle line, next to the
  /// episode and the decoded resolution.
  final String? quality;

  /// Headers the request needs. A WebDAV share has no token in its URL, so the
  /// Basic credential has to ride along here; every other source passes none.
  final Map<String, String> headers;

  /// 设置页「浏览器 UA」的值。空串使用播放器自己的平台默认值。
  final String customUserAgent;

  /// 已经缓存到本地的下一集文件。非空时用本地文件播放，[url] 仍用于投屏和历史。
  final String? preloadFile;

  /// Episode labels for the next/prev controls and the title suffix. Empty for
  /// films.
  final List<String> episodes;

  /// Index of the episode currently playing, when [episodes] is non-empty.
  final int? episodeIndex;

  /// 切线路后由上层重开这一页时置 true：首帧直接打开选集抽屉并把线路区
  /// 展开，让用户接着看新线路下的剧集列表，不用再点一次选集。
  final bool openEpisodePanel;

  /// Where to seek on open, for 续播. Carries the total it was recorded against
  /// so the clock can refuse it when the stream is a different cut.
  final ResumePoint? resume;

  /// How much of the head and tail the viewer asked to skip, from the settings
  /// page — the value every work uses unless it has an [skipOverride] of its own.
  /// [SkipRule.none] when the feature is off or nothing was configured; the
  /// player never guesses where an intro ends.
  final SkipRule skipGlobal;

  /// What this work set for itself; [SkipOverride.none] means "follow global".
  /// The rule actually in force is `skipGlobal.mergeOverride(skipOverride)`,
  /// derived here so the two halves cannot drift out of sync in the caller.
  final SkipOverride skipOverride;

  /// The 跳过片头片尾 master switch, so the panel can explain why a pick would
  /// have no effect instead of silently doing nothing.
  final bool skipEnabled;

  /// Called when the viewer picks an intro/outro for this work. The caller
  /// persists it and rebuilds with the merged [skip], which the clock adopts
  /// mid-session.
  final ValueChanged<SkipOverride>? onSkip;

  /// Volume (0-150, default 100) and speed to open with — the values the last session was
  /// left at, not a hardcoded 100 / 1.0×.
  final int initialVolume;
  final double initialRate;

  /// Speed held while the viewer presses on the picture, from 设置 > 播放 >
  /// 长按倍速 (2x / 3x). Released speed is restored from mpv, never guessed.
  final double longPressRate;

  /// 1.1.9「播放手势位置」：`volumeLeft` 左音量右亮度，`brightnessLeft` 相反。
  /// 拖动画面左右半边时由 [gestureTargetFor] 决定调音量还是画面亮度。
  final String gesturePosition;

  /// 「上下滑动换集」：中央区单指纵滑换集。双指开关优先于它。
  final bool verticalEpisodeSwitch;

  /// 「双指滑动换集」：两指纵滑换集，开启后单指只保留音量/亮度手势。
  final bool twoFingerEpisodeSwitch;

  /// 画面比例短码（`AspectMode.slug`）。映射成 `BoxFit` 交给 `Video`。
  final String aspectFit;

  /// 画面调节五个量的当前值（亮度/对比度/饱和度/色相/伽马），值域 -100..100。
  final PictureAdjust pictureAdjust;

  /// 改画面比例 / 调节时通知上层持久化。
  final ValueChanged<String>? onAspectFit;
  final ValueChanged<PictureAdjust>? onPictureAdjust;

  /// 常驻信息浮层要显示的信息（有序）。空 = 不显示。这些信息来自 mpv 内核，
  /// 帧率/码率拿不到时显示 `--`（原版 ExoPlayer 也是这么处理的）。
  final List<PlayerInfoField> infoFields;

  /// 画面最底下的「迷你进度条」：常驻细线（蓝=已播、浅蓝=已缓冲），不随
  /// 操作菜单隐藏。
  final bool miniProgress;
  final Map<String, String> infoPositions;
  final ValueChanged<Map<String, String>>? onInfoPositionsChanged;
  final ValueChanged<bool>? onMiniProgressChanged;

  /// 设置页里的默认字幕：新开一集时先按它挑一条。这部作品已经记住过一条
  /// （包括「关闭」）时以记住的为准，偏好不插手。
  final SubtitlePref subtitlePref;

  /// 「优先字幕」：`follow` 跟随片源，`external` 在没有明确选择时优先外挂轨。
  /// 语义在 `services/track_choice.dart` 的 [resolveSubtitleTrack]。
  final String subtitlePriority;

  /// 字幕字号，见 [LcbSubtitleStyle]。media_kit 把字幕画成 Flutter 文本，
  /// 所以这个值直接进 `Video` 的 `subtitleViewConfiguration`。
  final int subtitleSize;

  /// 次字幕：显示在画面上方，和主字幕组成双语对照。关掉就一条都不画。
  final SecondarySubtitle secondarySubtitle;

  /// 这一集记着的本地字幕文件。null 表示没挂过；文件被删掉时由这里再核一次，
  /// 核不过就当作没记过，并把记忆清掉。
  final String? initialSubtitleFile;

  /// 弹幕源（内置源在前）与总开关。开关来自设置页，播放页底栏可以临时改；
  /// 关掉时一个请求都不发。
  final List<DanmakuSource> danmakuSources;
  final bool danmakuEnabled;
  final bool danmakuBlockTop;
  final bool danmakuBlockBottom;

  /// 底栏弹幕开关切换后写回设置，让下次进播放页沿用同一状态。
  final ValueChanged<bool>? onDanmakuChanged;
  final ValueChanged<bool>? onDanmakuBlockTop;
  final ValueChanged<bool>? onDanmakuBlockBottom;

  /// 原版 player_buttons：文字还是图标。
  final bool buttonsIcon;

  /// 播放页按钮布局：顶栏 / 底栏按钮的顺序与显隐。
  final PlayerButtonLayout buttonLayout;

  /// 设置页选的 mpv 解码方式：hardware / software。
  final String decoderMode;

  /// 「播放中异常退出」标记：key 跨线路稳定，label 给兼容模式列表展示。
  /// codecDegraded 为 true 时本页用拷贝式硬解（用户已选软解则仍软解）。
  final String? codecKey;
  final String? codecLabel;
  final bool codecDegraded;

  /// 仅本次启动刚从这条视频的异常退出恢复时为 true：只在这一次进播放页
  /// 提示降级；codecDegraded（持久兼容名单）只决定解码方式，不弹提示。
  final bool codecDegradedNotice;
  final Future<void> Function(String key, String label)? onPlaybackStart;
  final Future<void> Function(String key)? onPlaybackEnd;

  final String mpvConfig;
  final int mpvMaxBufferMB;
  final int mpvMaxBufferSeconds;
  final String mpvRenderer;
  final ValueChanged<String>? onDecoderModeChanged;
  final ValueChanged<Duration>? onIntroEnd;
  final ValueChanged<Duration>? onOutroLength;

  /// AI 字幕翻译配置；null 表示用户还没填 Key。
  final AiTranslationConfig? aiConfig;

  /// 取弹幕用。整个应用共用一个实例（store 持有），以便同一部剧换集时命中缓存。
  final DanmakuService? danmakuService;

  /// The lines the source offers for this work, and which one is playing.
  ///
  /// Stepping to another line is not a track change: it resolves a different
  /// URL through the source, so this page hands the decision (and where the
  /// viewer was) back to the caller instead of trying it itself.
  final List<String> lines;
  final int lineIndex;
  final void Function(int index, ResumePoint carry)? onLine;

  /// 打不开时是否自动换线路（设置 > 播放 > 播放失败自动切换线路）。
  /// 页面只负责报「这一集打不开了」，换哪条、试过哪些由上层会话决定。
  final bool autoSwitchSource;
  final void Function(ResumePoint carry)? onAutoSwitchLine;

  /// Identifies "this work on this line" for remembering track picks, e.g.
  /// `'<item id>|<line name>'`. Null disables the remembering.
  final String? trackKey;

  /// Tracks the viewer picked on this line last time.
  final TrackPrefs trackPrefs;

  /// Called when the viewer picks a track, so the caller can persist it.
  final void Function(String key, TrackPrefs prefs)? onTrackPrefs;

  /// Invoked with the next episode index when the user steps; null hides the
  /// step controls (films).
  final ValueChanged<int>? onEpisode;

  final VoidCallback? onClose;

  /// Reports the final playback position and total duration when the player is
  /// torn down, so the shell can persist it for 续播.
  final void Function(Duration position, Duration duration)? onProgress;

  /// Reports the volume and speed the session ended on.
  final void Function(int volume, double rate)? onPrefs;

  /// Called once when playback reaches the tail the viewer asked to skip. The
  /// shell decides what that means (next episode, or just finish); null leaves
  /// the stream playing to its natural end.
  final VoidCallback? onOutro;

  /// Called once when the stream plays to its natural end (mpv reached EOF and
  /// stopped, rather than the page hitting the configured tail cut-off). The
  /// shell decides whether that means the next episode or nothing at all; a
  /// film is left sitting on its last frame instead of being closed.
  final VoidCallback? onFinished;

  /// Reports the stream's duration once known, so the shell can decide whether
  /// the next short episode is worth preloading. Repeated mpv events with the
  /// same value are not reported again.
  final ValueChanged<Duration>? onDurationChanged;

  /// 挂上 / 取消外挂字幕时通知上层，让它把这件事记在这一集上（原版的说法是
  /// 「下载的字幕记在这一集上，下次播这一集会自动挂上」）。
  final ValueChanged<String?>? onSubtitleFile;

  /// 短剧预载状态提示（正在预载 / 失败重试 / 未完成等），由 shell 写入，
  /// 本页监听后走统一的顶部临时提示。null 表示不显示。
  final ValueNotifier<String>? preloadNotice;

  /// Screen-sleep guard. The shell passes one shared instance so switching
  /// episodes — which mounts the next player before disposing this one — cannot
  /// end with the lock released. Null falls back to a private one.
  final Awake? awake;

  /// Ctrl+Alt+H signal from the shell. When it fires the player pauses before
  /// the shell minimizes the window, so coming back never auto-plays.
  final BossKeyNotifier? bossKey;

  /// The shell's boss-key handler (pause + minimize). The player holds focus
  /// while open, so the shell's own shortcut scope cannot see Ctrl+Alt+H; the
  /// player rebinds the same key to this callback to keep the hotkey alive.
  final VoidCallback? onBossKey;

  /// 用户在「设置 → 播放 → 电脑快捷键」里自定义的绑定。默认值和旧常量一致，
  /// 不传时行为不变（老测试与未接设置的调用方都走这条）。
  final ShortcutActivator? bossActivator;
  final String? miniWindowKey;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 播放页右下角那几个互斥面板：倍速 / 字幕 / 弹幕 / 信息 / 片头片尾 / 比例 / 画面 / 选集。
///
/// 字幕、比例、画面是三个按钮，对应原版底栏的三个文字按钮；线路 / 画质 / 音轨
/// 不再单独占一个面板，直接并进了选集抽屉的剧集列表上方。
enum _PlayerPanel {
  subtitle,
  danmaku,
  info,
  skip,
  aspect,
  picture,
  episodes
}

class _PlayerPageState extends State<PlayerPage> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);

  /// Decides every seek this session makes. Fed from the two streams below.
  late final PlaybackClock _clock = PlaybackClock(
    resume: widget.isLive ? null : widget.resume,
    skip: _mergedSkip,
  );

  /// The rule in force right now, and the one the clock was last told about.
  ///
  /// The master switch gates the merge as well, so a work's own override can
  /// never outlive "跳过片头片尾: 关" — otherwise turning the feature off in
  /// settings would leave some shows still jumping.
  SkipRule get _mergedSkip => widget.isLive || !widget.skipEnabled
      ? SkipRule.none
      : widget.skipGlobal.mergeOverride(widget.skipOverride);
  late SkipRule _appliedSkip = _mergedSkip;

  late final Awake _awake = widget.awake ?? SystemAwake();

  /// 播放页自己的焦点节点。shell 和 player 挂在同一个 FocusScope 里，而
  /// Flutter 的 autofocus 在每个 Scope 只兑现一次 —— shell 先挂载已经占掉
  /// 了那个名额，后插入的播放页再写 autofocus: true 会被直接忽略，焦点留在
  /// shell，方向键一个都到不了下面的 CallbackShortcuts。所以这里显式
  /// requestFocus() 把焦点真正抢过来（见 initState 的 post-frame 回调）。
  final FocusNode _shortcutFocus = FocusNode(debugLabel: 'LcbPlayer');

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _bufferSub;
  StreamSubscription<VideoParams>? _videoParamsSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<double>? _volumeSub;
  StreamSubscription<double>? _rateSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;
  StreamSubscription<List<String>>? _subtitleSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _completedSub;
  VoidCallback? _bossListener;

  /// media_kit's track objects, indexed by mpv's track id, plus the options the
  /// panel renders — one mapping serves both, see [MappedTracks].
  MappedTracks _mapped = MappedTracks(const Tracks());

  TrackChoices _choices = TrackChoices.none;

  /// What the viewer picked on this line, restored once the real list arrives.
  TrackPrefs _prefs = TrackPrefs.empty;

  /// The remembered picks are applied exactly once. mpv reports `auto` and then
  /// its own default; without this flag the second event would overwrite the
  /// viewer's choice right after they made it.
  bool _restored = false;

  /// 次字幕：mpv 用 `secondary-sid` 选第二条轨，当前这一句从 media_kit 的
  /// `secondary-sub-text` 报出来，我们照主字幕的字号在画面上方自己画——两条
  /// 字幕走同一个渲染器，字号设置对它们才是一致的。
  String _secondaryText = '';

  /// AI 翻译出来的那一行，画在画面上方；没有真实次字幕时接它的位置。
  String _aiText = '';
  String _aiLastSource = '';
  bool _aiOn = false;
  Timer? _aiTimer;
  String? _secondaryId;
  bool _secondaryNoticed = false;

  /// 外挂字幕：当前挂着的文件、它的显示名，以及是否已经交给 mpv。
  String? _externalPath;
  String? _externalLabel;
  bool _externalAttached = false;
  bool _pickingSubtitle = false;

  /// 右下角那一个槽位：倍速 / 字幕 / 弹幕 / 信息 / 片头片尾 / 比例 / 画面 / 选集
  /// 同时只会开一个，所以存的是「现在开着哪个」而不是各管各的 bool。
  ///
  /// 以前是三个 bool 各自在 setState 里把别人关掉，加一个面板就要改三处；
  /// 拆到六个之后这种写法一定会漏。
  _PlayerPanel? _panel;

  /// 只在切线路后重开这一页的第一次构建里展开线路区；之后用户关掉再开
  /// 选集抽屉，恢复默认的收起状态。
  bool _expandTracksOnOpen = false;

  /// 常驻信息浮层的开关。字段由设置页决定；这里只管这一场看不看。

  /// 画面比例与调节的当前值。比例从 widget 进来，调节滑一下改一下（同时下发
  /// mpv 属性 + 通知上层持久化），不额外存一份会漂移的状态。
  late String _aspectFit = widget.aspectFit;
  late PictureAdjust _adjust = widget.pictureAdjust;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  VoidCallback? _preloadNoticeListener;
  Duration _buffer = Duration.zero;
  bool _playing = true;
  bool _buffering = false;
  double _volume = 100;
  double _rate = 1.0;

  /// mpv's rate before a picture long-press. `_rate` is overwritten by the
  /// rate stream as soon as we change speed, so it cannot serve as its own
  /// undo value here.
  double? _rateBeforeLongPress;
  bool _seeking = false;
  double _seekValue = 0;

  /// 播放器报出来的、还没出画面时的那句话。非空时画面上盖一层「这一集打不开」，
  /// 而不是让一片黑和加载中长得一模一样。
  String? _openError;
  bool _retrying = false;

  /// 本次交给 mpv 的是否为去广告清洗代理地址；失败时自动回退直连一次。
  bool _usingCleaner = false;
  bool _directFallbackTried = false;
  bool _fallbackInProgress = false;
  String? _pendingFallbackError;
  Timer? _fallbackTimer;
  String? _lastOpenUrl;

  /// 观看活动统计：只有真正在播放（未暂停、非直播、已有片长）时每秒累加。
  Timer? _watchTimer;
  DateTime _watchLast = DateTime.now();
  int _watchPendingMs = 0;

  /// AI 播放诊断用的滚动日志：每 5 秒一条真实 tick，加播放器错误。
  /// 同时按需落盘（1.1.9「每次播放单独存一个日志文件」），落盘内容当场脱敏。
  final PlaybackLogBuffer _diagnoseLog = PlaybackLogBuffer();
  PlaybackLogFile? _logFile;
  bool _logStarted = false;
  DateTime _lastDiagnoseTick = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _beginLog() async {
    try {
      _logFile = await PlaybackLogStore.start(title: widget.title, url: widget.url);
    } on Object {
      // 建日志失败绝不影响播放。
    }
  }

  /// 写一条日志：内存给 AI 诊断，磁盘留档（脱敏）。失败绝不影响播放。
  void _log(String line) {
    _diagnoseLog.add(line);
    if (!_logStarted) {
      _logStarted = true;
      _beginLog();
    }
    final file = _logFile;
    if (file != null) {
      PlaybackLogStore.append(file, line).catchError((Object _) {});
    }
  }

  /// 常驻信息浮层的数据来源。分辨率从 `video-params` 来（首次解码出帧才有），
  /// 帧率/码率走 mpv 属性（`estimated-vf-fps` / `video-bitrate`），都是异步、
  /// 拿不到就空——浮层用 `--` 表示「还没有」。
  int? _dw;
  int? _dh;
  String? _fps;
  bool _infoProbed = false;

  /// The tail cut-off already fired for this session, so the episode counts as
  /// finished rather than "stopped at 96%".
  bool _completed = false;
  bool _outroHandled = false;

  /// Natural end already reported. mpv keeps `completed` true, and seeking
  /// backwards clears it and lets it fire again, so the callback is gated.
  bool _finishedHandled = false;

  /// A short-lived line explaining an automatic jump, so the viewer is not left
  /// wondering why the picture moved on its own.
  String? _notice;
  Timer? _noticeTimer;

  /// 这一集的弹幕、开关状态，以及上一次去要弹幕的结果。
  ///
  /// 开关来自设置页（`显示弹幕`），底栏的按钮只改这一次播放；[_danmakuNote]
  /// 存「为什么没有」——没源、要凭据、没匹配到，都要能在画面上说出来。
  List<DanmakuComment> _danmaku = const [];
  late bool _danmakuOn;
  bool _danmakuLoading = false;
  bool _danmakuAsked = false;
  String? _danmakuNote;

  bool _fullScreen = false;
  bool _miniWindow = false;
  bool _maximized = false;
  late String _decoderMode;
  double _danmakuOpacity = 0.92;
  double _danmakuFontSize = 22;
  DlnaDevice? _castDevice;
  Rect? _savedBounds;

  bool _controlsVisible = true;
  Timer? _hideTimer;

  /// _open() reads StoreScope; that inherited widget is only available after
  /// initState has returned. Guard the one-shot start so hot reload cannot
  /// restart playback a second time when dependencies are re-resolved.
  bool _opened = false;

  bool get _hasNext =>
      widget.episodes.isNotEmpty && widget.episodeIndex != null;

  @override
  void initState() {
    super.initState();
    if (widget.openEpisodePanel) {
      _panel = _PlayerPanel.episodes;
      _expandTracksOnOpen = true;
    }
    // autofocus 不够：shell 的 autofocus 先挂载、已经用掉了这个 Scope 唯一的
    // 名额。必须等这一帧挂完再显式抢焦点，方向键才能落到本页的绑定上。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _expandTracksOnOpen = false;
      _shortcutFocus.requestFocus();
      if (widget.codecDegradedNotice) {
        _showNotice('上次播放时应用异常退出，这类视频已改用兼容的硬解方式');
      }
    });
    _decoderMode = VideoCodecGuard.effectiveMode(
      widget.decoderMode,
      compat: widget.codecDegraded,
    );
    final codecKey = widget.codecKey;
    if (codecKey != null && codecKey.isNotEmpty) {
      unawaited(
        widget.onPlaybackStart?.call(
          codecKey,
          widget.codecLabel ?? widget.title,
        ),
      );
    }
    _danmakuOn = initialDanmakuOn(widget.danmakuEnabled);
    final notice = widget.preloadNotice;
    if (notice != null) {
      _preloadNoticeListener = () {
        final text = notice.value;
        if (text.isNotEmpty) _showNotice(text);
      };
      notice.addListener(_preloadNoticeListener!);
    }
    if (playerDesktopWindowing()) {
      windowManager.isMaximized().then((value) {
        if (mounted) setState(() => _maximized = value);
      });
    }
    _prefs = widget.trackPrefs;
    _positionSub = _player.stream.position.listen((d) {
      if (!_seeking) _position = d;
      final tickAt = DateTime.now();
      if (tickAt.difference(_lastDiagnoseTick).inSeconds >= 5) {
        _lastDiagnoseTick = tickAt;
        _log(_diagnoseTickLine());
      }
      _clock.onPosition(d);
      _pumpClock();
      if (_clock.takeOutro()) _fireOutro();
      if (mounted) setState(() {});
    });
    _durationSub = _player.stream.duration.listen((d) {
      _clock.onDuration(d);
      if (d > Duration.zero) {
        if (d != _duration) widget.onDurationChanged?.call(d);
        _duration = d;
        // 有时长说明这一集真的开了：之前那句失败信息（如果还在）已经过期。
        _openError = null;
        _retrying = false;
      }
      _pumpClock();
      if (mounted) setState(() {});
    });
    // 播放器 / mpv 的报错。以前只 debugPrint，打不开时画面一片黑，和加载中
    // 分不出来；现在没出画面就把它摆出来，让「打不开」和「在加载」长得不一样。
    _errorSub = _player.stream.error.listen(_onPlaybackError);
    // 自然播完：mpv 到 EOF 后 `completed` 置 true，画面停在最后一帧、playing
    // 变 false。没有这条订阅时整页就僵在那里——「自动播放下一集」缺的正是
    // 这个信号（片尾跳过走的是另一条路，见 _fireOutro）。
    _completedSub = _player.stream.completed.listen((done) {
      if (done) _onPlaybackFinished();
    });
    _bufferSub = _player.stream.buffer.listen((d) {
      if (_buffer == d) return;
      _buffer = d;
      if (mounted) setState(() {});
    });
    // 分辨率：`video-params/dw × dh` 首次解码出帧才报，之前都是 null。
    // 帧率/码率拿不到（或 mpv 还没算出来）时浮层显示 `--`，与原版一致。
    _videoParamsSub = _player.stream.videoParams.listen((p) {
      if (_dw == p.dw && _dh == p.dh) return;
      _dw = p.dw;
      _dh = p.dh;
      if (mounted) setState(() {});
      _probeInfo();
    });
    _playingSub = _player.stream.playing.listen((p) {
      _playing = p;
      if (mounted) setState(() {});
    });
    _player.stream.buffering.listen((b) {
      _buffering = b;
      if (mounted) setState(() {});
    });
    _volumeSub = _player.stream.volume.listen((v) {
      _volume = v;
      if (mounted) setState(() {});
    });
    _rateSub = _player.stream.rate.listen((r) {
      _rate = r;
      if (mounted) setState(() {});
    });
    _tracksSub = _player.stream.tracks.listen(_onTracks);
    // [0] 是主字幕（Video 自己画），[1] 是 `secondary-sub-text`。次字幕只能由
    // 我们画：media_kit 只把主字幕交给 `SubtitleViewConfiguration`。
    _subtitleSub = _player.stream.subtitle.listen((lines) {
      if (!mounted) return;
      // mpv 关掉 `secondary-sid` 之后仍会保留最后一行 `secondary-sub-text`，
      // 所以「关」这件事由这里拦：没有选次字幕轨时，一个字段都不画。
      final text = _secondaryId == null
          ? ''
          : (lines.length > 1 ? lines[1] : '');
      if (text != _secondaryText) setState(() => _secondaryText = text);
      if (_aiOn && lines.isNotEmpty) _scheduleAi(lines[0]);
    });
    _externalPath = widget.initialSubtitleFile;
    _trackSub = _player.stream.track.listen((t) {
      if (!mounted) return;
      // Together with the empty track list, mpv resets the selection to
      // `auto` when it unloads a finished stream. Keeping the last real
      // selection is what makes the panel still show which track was playing
      // on a paused final frame.
      final unloaded =
          t.video.id == 'auto' &&
          t.audio.id == 'auto' &&
          t.subtitle.id == 'auto';
      if (unloaded && !_choices.isEmpty) return;
      setState(() {
        _choices = _choices.copyWith(
          videoId: t.video.id,
          audioId: t.audio.id,
          subtitleId: t.subtitle.id,
        );
      });
      // 主字幕变了，次字幕要重新核一遍——不能和主字幕用同一条轨。
      _applySecondary();
    });

    // 老板键：shell 发信号时先停住再让它最小化，回来保持暂停。
    final boss = widget.bossKey;
    if (boss != null) {
      _bossListener = () => _player.pause();
      boss.addListener(_bossListener!);
    }

    // A viewer who starts an episode and walks away should come back to a
    // playing episode, not a locked screen.
    _awake.hold();
    // 弹幕高亮默认关着：进播放页不发任何弹幕请求。设置里的「显示弹幕」只是
    // 允许，真正开还是关由底栏按钮决定——原版进页面不会先弹一句要 AppId。
    _startWatchClock();
  }

  /// 观看活动计时：只有真正在播放（未暂停、非直播、已拿到片长且未报错）
  /// 才按真实经过的秒数累加；拖动进度条不会凭空增加观看时长。
  void _startWatchClock() {
    _watchLast = DateTime.now();
    _watchPendingMs = 0;
    _watchTimer?.cancel();
    _watchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      final elapsed = now.difference(_watchLast);
      _watchLast = now;
      if (!mounted) return;
      final counting =
          _playing &&
          !widget.isLive &&
          _duration > Duration.zero &&
          _openError == null;
      if (!counting) {
        _watchPendingMs = 0;
        return;
      }
      _watchPendingMs += elapsed.inMilliseconds.clamp(0, 3000);
      if (_watchPendingMs < 1000) return;
      final seconds = _watchPendingMs ~/ 1000;
      _watchPendingMs -= seconds * 1000;
      final isSeries = widget.episodes.length > 1;
      final episodeKey = isSeries && widget.episodeIndex != null
          ? '${widget.episodeIndex}'
          : null;
      unawaited(
        WatchActivityStore.instance.record(
          seconds: seconds,
          title: widget.title,
          isSeries: isSeries,
          episodeKey: episodeKey,
          // 题材来自源数据的 categories；没有就不传，页面上会归到「未分类」。
          categories: widget.badgeItem?.categories ?? const [],
        ),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    unawaited(_open());
  }

  Future<void> _applyDecoder() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty(
        'hwdec',
        VideoCodecGuard.hwdecFor(_decoderMode),
      );
    } on Object {
      // 不支持的属性交给 mpv 自己忽略；不能因为一个解码偏好挡住播放。
    }
  }

  /// 1.1.9「内核设置 → MPV」：缓冲大小/时长在开播前写成 mpv 属性。
  /// `demuxer-max-bytes` 按 MB 换算，`demuxer-readahead-secs` 是秒；两者先到
  /// 哪个就停哪个，和原版说明一致。放在自定义配置之前，让 mpv.conf 覆盖。
  /// 渲染器不在这里写：media_kit 靠 `vo=libmpv` 把画面画进 Flutter Texture，
  /// 覆盖成 gpu 会让 libmpv 自己开原生窗口（详见 [mpvKernelProps]）。
  Future<void> _applyMpvKernelSettings() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    final props = mpvKernelProps(
      maxBufferMB: widget.mpvMaxBufferMB,
      maxBufferSeconds: widget.mpvMaxBufferSeconds,
    );
    for (final entry in props.entries) {
      try {
        await platform.setProperty(entry.key, entry.value);
      } on Object {
        // 属性在当前内核不存在时交给 mpv 忽略，不挡住播放。
      }
    }
  }

  /// 1.1.9「自定义 mpv.conf」：在硬解等内置设置之后逐行应用，可覆盖它们。
  /// 每行解析成 mpv 属性；mpv 不认识的属性自己忽略，坏行已在解析时跳过。
  Future<void> _applyMpvConfig() async {
    if (widget.mpvConfig.trim().isEmpty) return;
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    for (final entry in MpvConfig.parse(widget.mpvConfig).entries) {
      try {
        await platform.setProperty(entry.key, entry.value);
      } on Object {
        // 不支持的属性交给 mpv 忽略；一段自定义配置不该挡住播放。
        debugPrint('LcbPlayer: ignored mpv.conf key ${entry.key}');
      }
    }
  }

  /// 原版顶栏闪电：当场切硬解/软解，不弹面板。
  void _toggleDecoder() {
    // 命中兼容记录时「开硬解」只回到拷贝式，不能绕过降级再用直出硬解。
    final next = _decoderMode == 'software'
        ? (widget.codecDegraded ? VideoCodecGuard.copy : VideoCodecGuard.direct)
        : VideoCodecGuard.software;
    setState(() => _decoderMode = next);
    // copy 是本页内部的降级档位，不写进全局设置，免得清记录后仍卡在兼容模式。
    widget.onDecoderModeChanged?.call(
      next == VideoCodecGuard.copy ? VideoCodecGuard.direct : next,
    );
    unawaited(_applyDecoder());
    _showNotice(
      next == VideoCodecGuard.software
          ? '硬解已关：软件解码'
          : next == VideoCodecGuard.copy
              ? '硬解已开：兼容模式（拷贝式）'
              : '硬解已开：硬件解码',
    );
  }

  /// 原版顶栏 |<：把当前播放点设为片头结束，全集共用。
  void _setIntroEnd() {
    if (_duration <= Duration.zero || _position <= Duration.zero) {
      _showNotice('还没有可设置的片头位置');
      return;
    }
    widget.onIntroEnd?.call(_position);
    _showNotice('片头：以后每集跳过到 ${_mmss(_position)}');
  }

  /// 原版顶栏 >|：把当前剩余时长设为片尾长度，全集共用。
  void _setOutroLength() {
    final remaining = _duration - _position;
    if (remaining <= Duration.zero) {
      _showNotice('已经没有片尾可设置');
      return;
    }
    widget.onOutroLength?.call(remaining);
    _showNotice('片尾：以后每集提前 ${remaining.inSeconds} 秒结束');
  }

  void _showComments() => showCommentsDialog(context);

  /// AI 播放诊断：把这一场的真实状态和滚动日志交给用户自己配的大模型。
  /// 没配置 Key 时明确说清楚，不发请求，也不摆一个点了没反应的按钮。
  void _showDiagnose() {
    final ai = widget.aiConfig;
    if (ai == null || !ai.ready) {
      _showNotice('请先到设置配置 AI 大模型和 API Key');
      return;
    }
    showPlaybackDiagnoseSheet(
      context,
      config: AiRepairConfig(
        baseUrl: ai.baseUrl,
        model: ai.model,
        apiKey: ai.apiKey,
      ),
      collect: _diagnoseContext,
    );
  }

  String _diagnoseTickLine() {
    final ahead = _buffer - _position;
    return 'tick pos=${_position.inSeconds}s buf=${_buffer.inSeconds}s '
        'ahead=${ahead.inSeconds}s buffering=$_buffering '
        'size=${_dw ?? '-'}x${_dh ?? '-'} fps=${_fps ?? '-'}';
  }

  PlaybackDiagnoseContext _diagnoseContext() => PlaybackDiagnoseContext(
        title: widget.title,
        url: widget.url,
        platform: playbackDiagnosePlatform(),
        kernel: 'MPV (libmpv)',
        decoderMode: _decoderMode,
        positionSeconds: _position.inSeconds,
        durationSeconds: _duration.inSeconds,
        bufferSeconds: _buffer.inSeconds,
        buffering: _buffering,
        quality: widget.quality,
        videoSize: (_dw != null && _dh != null) ? '${_dw}x$_dh' : null,
        fps: _fps,
        error: _openError,
        headerNames: widget.headers.keys.toList(),
        log: _diagnoseLog.text,
      );

  // ---------------------------------------------------------------------------
  // Danmaku (弹幕)
  // ---------------------------------------------------------------------------

  /// 这一集对应的剧集名：有集号就用集号那一条，电影退化成「1」。
  String get _episodeLabel {
    final index = widget.episodeIndex;
    if (index == null || widget.episodes.isEmpty) return '1';
    if (index < 0 || index >= widget.episodes.length) return '${index + 1}';
    return widget.episodes[index];
  }

  /// 去弹幕源要这一集的弹幕。失败也要留一句话，不能只是"什么都没发生"。
  Future<void> _loadDanmaku() async {
    if (_danmakuLoading) return;
    if (danmakuSourcesNeedCredentials(widget.danmakuSources)) return;
    final service = widget.danmakuService;
    if (service == null) {
      setState(() => _danmakuNote = '弹幕服务没有初始化');
      return;
    }
    setState(() {
      _danmakuLoading = true;
      _danmakuNote = null;
    });
    final outcome = await service.load(
      title: widget.title,
      episode: _episodeLabel,
      sources: widget.danmakuSources,
    );
    if (!mounted) return;
    setState(() {
      _danmakuLoading = false;
      _danmakuAsked = true;
      _danmaku = outcome.episode?.comments ?? const [];
      _danmakuNote = outcome.hasContent ? null : outcome.message;
    });
    if (outcome.hasContent) {
      _showNotice(
        '弹幕已开 · ${_danmaku.length} 条'
        '（${outcome.episode!.match.label}）',
      );
    } else {
      _showNotice(outcome.message);
    }
  }

  void _toggleDanmakuPanel() => _togglePanel(_PlayerPanel.danmaku);

  void _toggleDanmaku() {
    final outcome = danmakuToggleOutcome(
      current: _danmakuOn,
      sources: widget.danmakuSources,
    );
    if (outcome == DanmakuToggleOutcome.blocked) {
      // 用户主动想开才说一次；没读到配置就直接拦住，不发注定 401 的请求。
      _showNotice(
        '弹弹play 要求 AppId/AppSecret：到 dandanplay 开发者后台申请，'
        '填到「设置 → 弹幕源」后再开',
      );
      return;
    }
    final next = outcome.persistedValue;
    setState(() => _danmakuOn = next);
    // 写回设置：下次进播放页读到的就是这个状态，底栏不会再莫名高亮。
    widget.onDanmakuChanged?.call(next);
    if (!next) {
      _showNotice('弹幕已关');
      return;
    }
    if (_danmaku.isNotEmpty) {
      _showNotice('弹幕已开 · ${_danmaku.length} 条');
      return;
    }
    // 上次没要到（没源 / 没匹配到）时，重新打开就再试一次，别把失败记一辈子。
    if (_danmakuAsked && _danmakuNote != null) _danmakuAsked = false;
    unawaited(_loadDanmaku());
  }

  Future<void> _open({bool forceDirect = false}) async {
    _openError = null;
    _retrying = true;
    if (!forceDirect) _directFallbackTried = false;
    // 在任何 await 之前读设置，避免跨 async gap 使用 context。
    final adFilter = StoreScope.of(context).settings.m3u8AdFilter;
    if (mounted) setState(() {});
    try {
      // Both are mpv properties, so they hold across the upcoming load.
      // hwdec must be set here, after the native player exists; doing it from
      // initState could hand mpv a property write before its handle is ready.
      await _applyDecoder();
      await _applyMpvKernelSettings();
      await _player.setVolume(widget.initialVolume.toDouble());
      // 旧的连续滑块可能把 1.38x 写进默认倍速，开播时吸附到最近的固定档。
      await _player.setRate(snapPlaybackRate(widget.initialRate));
      // 原版明文：自定义配置在其它设置之后应用，可以覆盖它们（含音量/倍速）。
      await _applyMpvConfig();
      final headers = <String, String>{
        'User-Agent': widget.customUserAgent.trim().isEmpty
            ? _ua
            : widget.customUserAgent.trim(),
        ...widget.headers,
      };
      // Some CDNs splice an ad pod into the same HLS playlist; when it ends mpv
      // reports a new timeline and the bar jumps back to 00:00. Serve the
      // playlist through our loopback cleaner instead of handing the polluted
      // one to mpv. Non-HLS URLs are returned unchanged. A preloaded local file
      // needs no cleaner and no HTTP headers.
      final local = widget.preloadFile;
      // 1.1.9「去除 m3u8 插播广告」：关掉时把原始 HLS 地址直接交给内核，
      // 只有开着才走本机 loopback 清洗。默认开，对齐原版。清洗路径若在
      // 出画面之前就报错（部分 iOS 设备上本机 loopback 或清洗请求失败），
      // `_onPlaybackError` 会自动改拿原始地址直连一次。
      final useCleaner = local == null && adFilter && !forceDirect;
      final url = local ??
          (useCleaner
              ? await HlsCleanProxy.instance.wrap(
                  widget.url,
                  headers: headers,
                )
              : widget.url);
      _usingCleaner = local == null && useCleaner && url != widget.url;
      _lastOpenUrl = url;
      // `start` is only a hint: mpv applies it while loading and drops it for
      // some HLS streams. The clock verifies the landing and re-issues the seek
      // when it did not take, so this stays a fast path rather than the truth.
      await _player.open(
        Media(
          url,
          start: widget.resume?.position,
          httpHeaders: local == null ? headers : const {},
        ),
        play: true,
      );
    } catch (e) {
      debugPrint('LcbPlayer: open failed: $e');
      _onPlaybackError('$e');
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
    _scheduleHide();
  }

  /// 播放器报错：还没出画面才算「这一集打不开」。
  ///
  /// 收流正常之后 mpv 仍会零星报一些非致命错误（封面、章节、某条轨），那些
  /// 不该盖住正在放的画面，所以有时长就把它们只记进日志。
  ///
  /// 每次打开只留**第一条**。实测（`tool/verify_playback_error_live.dart`）同一个
  /// 失败会连着报两句：先是一句具体的（`tcp: Connection … failed` /
  /// `Cannot open file …`），再补一句笼统的 `Failed to open <url>.`。留下第一句
  /// 才说得清是网络、是文件还是地址。
  void _onPlaybackError(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    _log('error: $text');
    if (_duration > Duration.zero) {
      debugPrint('LcbPlayer: non-fatal player error: $text');
      return;
    }
    if (_fallbackInProgress) {
      // 回退直连加载中：旧地址的重复错误先记下，等新地址稳定一会儿再判断。
      _pendingFallbackError = text;
      debugPrint('LcbPlayer: error while opening direct fallback: $text');
      return;
    }
    if (_usingCleaner &&
        !_directFallbackTried &&
        widget.preloadFile == null &&
        mounted) {
      _directFallbackTried = true;
      _fallbackInProgress = true;
      _pendingFallbackError = null;
      debugPrint('LcbPlayer: cleaned URL failed, retry direct: $text');
      _log('fallback-direct: $text');
      unawaited(_open(forceDirect: true));
      _fallbackTimer?.cancel();
      _fallbackTimer = Timer(const Duration(milliseconds: 900), () {
        _fallbackInProgress = false;
        final pending = _pendingFallbackError;
        _pendingFallbackError = null;
        if (pending != null &&
            mounted &&
            _duration == Duration.zero &&
            _openError == null) {
          _onPlaybackError(pending);
        }
      });
      return;
    }
    if (_openError != null) {
      debugPrint('LcbPlayer: follow-up error (kept the first): $text');
      return;
    }
    if (!mounted) return;
    setState(() {
      _openError = text;
      _retrying = false;
    });

    // 自动换线路：把「打不开了」交给上层，它按会话记住的尝试表挑一条没试过
    // 的。只报一次——上面的 _openError 去重保证同一失败不会连切两次。
    if (widget.autoSwitchSource) {
      widget.onAutoSwitchLine?.call(
        ResumePoint(
          positionMs: _position.inMilliseconds,
          totalMs: _duration.inMilliseconds,
        ),
      );
    }
  }

  void _retryOpen() {
    unawaited(_open());
  }

  Future<void> _copyPlaybackDiagnostics() async {
    final lines = <String>[
      'raw: ${_openError ?? ''}',
      'widget_url: ${widget.url}',
      if (_lastOpenUrl != null && _lastOpenUrl != widget.url)
        'player_url: $_lastOpenUrl',
      if (widget.headers.isNotEmpty)
        'headers: ${widget.headers.entries.map((e) => '${e.key}=${e.value}').join(' | ')}',
      'cleaner: $_usingCleaner directFallback: $_directFallbackTried',
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) _showNotice('错误详情已复制，发给作者即可定位');
  }

  /// 网盘线路打不开时，原版把人引到源自己的配置网页确认登录。只有当前源
  /// 真能启动猫源时才摆这个按钮——否则按下去只会得到一个诚实空态。
  VoidCallback? _catPanelAction() {
    final store = StoreScope.maybeOf(context);
    if (store == null || store.spider == null) return null;
    final source = store.currentSource;
    if (source == null || store.spiderAddressOf(source) == null) return null;
    return () => unawaited(openCatPanel(context, store: store));
  }

  // ---------------------------------------------------------------------------
  // Tracks (画质 / 音轨 / 字幕轨)
  // ---------------------------------------------------------------------------

  /// The stream published its track list — map it into what the panel shows,
  /// then (once) put back what the viewer had chosen on this line.
  ///
  /// mpv's `auto` / `no` entries are dropped here: they are control verbs, not
  /// tracks. 「关闭」 is added by the panel itself, where it means something.
  void _onTracks(Tracks tracks) {
    if (!mounted) return;
    final mapped = MappedTracks(tracks);
    // mpv publishes an empty list when it unloads the stream (EOF, a new
    // `loadfile` in flight). That is "nothing is loaded right now", not "this
    // stream has no tracks", so the panel keeps the last real list instead of
    // collapsing into "没有可切换的轨道" over a paused last frame.
    if (mapped.isEmpty) return;
    _mapped = mapped;
    setState(() {
      _choices = mapped.choicesFor(_player.state.track);
    });
    _restorePicks();
    // 轨道到齐说明文件已经加载完，这时候 sub-add 才会被 mpv 接受。
    _attachExternalIfNeeded();
    _applySecondary();
  }

  /// Applies the remembered picks once, and only to tracks that still exist.
  ///
  /// A new episode on the same line usually numbers its tracks the same way,
  /// but nothing guarantees it: an id that is gone means "no opinion", so the
  /// player keeps its default instead of jumping to whatever now holds that
  /// number.
  void _restorePicks() {
    if (_restored || _choices.isEmpty) return;
    _restored = true;
    final current = _player.state.track;

    final video = _prefs.videoFor(_choices.video);
    if (video != null && video != current.video.id) {
      _setVideo(video, remember: false);
    }
    final audio = _prefs.audioFor(_choices.audio);
    if (audio != null && audio != current.audio.id) {
      _setAudio(audio, remember: false);
    }
    final subtitle = _prefs.subtitleFor(_choices.subtitle);
    // 这部作品记住过的选择（含「关闭」）优先；没有记忆时才用设置页的默认
    // 偏好。`null` 表示偏好也没有意见，交给播放器自己的默认。
    final wanted = resolveSubtitleTrack(
      remembered: subtitle,
      pref: widget.subtitlePref,
      externalFirst: widget.subtitlePriority == 'external',
      options: _choices.subtitle,
    );
    if (wanted != null && wanted != current.subtitle.id) {
      _setSubtitle(wanted, remember: false);
    }
  }

  void _setVideo(String id, {bool remember = true}) {
    final track = _mapped.videoTrack(id);
    if (track == null) return;
    _player.setVideoTrack(track);
    if (remember) _remember(_prefs.withVideo(id));
  }

  void _setAudio(String id, {bool remember = true}) {
    final track = _mapped.audioTrack(id);
    if (track == null) return;
    _player.setAudioTrack(track);
    if (remember) _remember(_prefs.withAudio(id));
  }

  void _setSubtitle(String id, {bool remember = true}) {
    final track = _mapped.subtitleTrack(id);
    if (track == null) return;
    _player.setSubtitleTrack(track);
    if (remember) _remember(_prefs.withSubtitle(id));
    // 主字幕换了，次字幕可能正好换成了同一条：同一句话画两遍没有意义。
    _applySecondary();
  }

  // ---------------------------------------------------------------------------
  // 次字幕（secondary-sub）
  // ---------------------------------------------------------------------------

  /// 按设置挑一条次字幕交给 mpv，再把它报出来的文字画在画面上方。
  ///
  /// 挑不到就什么都不做——宁可只显示主字幕，也不要拿一条错的语言凑数。
  void _applySecondary() {
    final want = widget.secondarySubtitle;
    if (want == SecondarySubtitle.off) {
      if (_secondaryText.isNotEmpty) setState(() => _secondaryText = '');
      if (_secondaryId != null) _setSecondary('no');
      return;
    }
    if (_choices.subtitle.isEmpty) return;
    final id = want.pick(_choices.subtitle, primaryId: _choices.subtitleId);
    if (id == null) {
      // 设了次字幕却挑不到，得说一声——否则观众只会以为设置没生效。
      if (!_secondaryNoticed) {
        _secondaryNoticed = true;
        _showNotice('这条流没有可用的次字幕');
      }
      return;
    }
    if (id == _secondaryId) return;
    _setSecondary(id);
  }

  void _setSecondary(String id) {
    _secondaryId = id == 'no' ? null : id;
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    // media_kit 没有暴露次字幕轨的 API，但 mpv 的属性可以直接设。
    unawaited(
      platform.command(['set', 'secondary-sid', id]).catchError((Object e) {
        debugPrint('LcbPlayer: secondary-sid failed: $e');
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // 外挂字幕（本地文件）
  // ---------------------------------------------------------------------------

  /// 打开文件选择器，把挑中的字幕挂上去并记在这一集上。
  void _scheduleAi(String source) {
    final text = source.trim();
    if (text.isEmpty || text == _aiLastSource) return;
    _aiTimer?.cancel();
    _aiTimer = Timer(const Duration(milliseconds: 400), () {
      _aiLastSource = text;
      unawaited(_translateLine(text));
    });
  }

  Future<void> _translateLine(String text) async {
    final config = widget.aiConfig;
    if (config == null || !config.ready) {
      _showNotice('请先到设置配置 AI 大模型和 API Key');
      if (mounted) setState(() => _aiOn = false);
      return;
    }
    try {
      final translated = await AiSubtitleTranslator.translate([text], config);
      if (!mounted) return;
      setState(() => _aiText = translated.isEmpty ? '' : translated.first);
    } on FormatException catch (error) {
      if (!mounted) return;
      _showNotice(error.message);
    }
  }

  void _toggleAiTranslation() {
    final next = !_aiOn;
    setState(() {
      _aiOn = next;
      if (!next) {
        _aiTimer?.cancel();
        _aiText = '';
        _aiLastSource = '';
      }
    });
    _showNotice(next ? 'AI 翻译已开' : 'AI 翻译已关');
  }

  Future<void> _searchSubtitles() async {
    final sites = [
      for (final raw in StoreScope.of(context).settings.subtitleSites)
        if ((raw['id'] as String?)?.isNotEmpty ?? false)
          SubtitleSite.fromJson(raw),
    ];
    final picked = await showRemoteDialog<SubtitleFile>(
      context: context,
      builder: (_) => SubtitleSearchDialog(sites: sites),
    );
    if (picked == null || !mounted) return;
    await _useSubtitleFile(picked);
  }

  Future<void> _pickSubtitleFile() async {
    if (_pickingSubtitle) return;
    _pickingSubtitle = true;
    try {
      final path = await chooseSubtitlePath();
      if (path == null || !mounted) return;
      final files = await openSubtitleFiles(path);
      if (files.isEmpty || !mounted) return;
      final picked = files.length == 1
          ? files.first
          : await _chooseFromArchive(files);
      if (picked == null || !mounted) return;
      await _useSubtitleFile(picked);
    } on SubtitleFileException catch (e) {
      _showNotice(e.message);
    } catch (e) {
      debugPrint('LcbPlayer: subtitle file failed: $e');
      _showNotice('字幕文件读取失败');
    } finally {
      _pickingSubtitle = false;
    }
  }

  /// 压缩包里有不止一条字幕时让用户挑；取消返回 null。
  /// 走统一单选弹框（白卡，随主题），不再用深色写死的 AlertDialog。
  Future<SubtitleFile?> _chooseFromArchive(List<SubtitleFile> files) {
    return showLcbChoiceDialog<SubtitleFile>(
      context: context,
      title: '这个字幕包里有 ${files.length} 个字幕',
      options: [
        for (final f in files) (value: f, label: f.label, hint: null),
      ],
      isCurrent: (_) => false,
    );
  }

  Future<void> _useSubtitleFile(SubtitleFile file) async {
    setState(() => _panel = null);
    _externalPath = file.path;
    _externalAttached = false;
    _attachExternalIfNeeded();
    widget.onSubtitleFile?.call(file.path);
    _showNotice('已加载字幕，下次播这一集会自动用它');
  }

  /// 把 [_externalPath] 交给 mpv。文件不在了就如实说，并请上层把记忆清掉。
  void _attachExternalIfNeeded() {
    final path = _externalPath;
    if (path == null || _externalAttached) return;
    _externalAttached = true;
    if (!File(path).existsSync()) {
      _externalPath = null;
      setState(() => _externalLabel = null);
      widget.onSubtitleFile?.call(null);
      _showNotice('字幕文件已丢失，记得重新选一个');
      return;
    }
    final name = path.split(Platform.pathSeparator).last;
    _player.setSubtitleTrack(
      SubtitleTrack.uri(
        Uri.file(path).toString(),
        title: name,
        language: 'und',
      ),
    );
    setState(() => _externalLabel = name);
  }

  /// 不再用外挂字幕：关掉字幕显示，并把这一集的记忆清掉（文件本身不动）。
  void _clearSubtitleFile() {
    setState(() {
      _externalPath = null;
      _externalLabel = null;
      _externalAttached = true;
      _panel = null;
    });
    _player.setSubtitleTrack(SubtitleTrack.no());
    widget.onSubtitleFile?.call(null);
    _showNotice('已取消外挂字幕');
  }

  /// Remembers a pick for this work+line so the next episode opens the same
  /// way. Written through the caller, which owns the settings store.
  void _remember(TrackPrefs next) {
    setState(() => _prefs = next);
    final key = widget.trackKey;
    if (key == null || key.isEmpty) return;
    widget.onTrackPrefs?.call(key, next);
  }

  void _toggleSubtitlePanel() => _togglePanel(_PlayerPanel.subtitle);

  void _toggleSkipPanel() => _togglePanel(_PlayerPanel.skip);

  Future<void> _toggleFullScreen() async {
    final next = !_fullScreen;
    await dispatchFullScreen(
      desktop: playerDesktopWindowing(),
      next: next,
      onDesktop: windowManager.setFullScreen,
      // Android 没有可改的窗口边框，全屏就是隐藏系统栏——与设置页
      // 「隐藏状态栏」走同一套 SystemChrome 接口，不是空点。
      onAndroid: (value) => SystemChrome.setEnabledSystemUIMode(
        value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
    await applyPlayerOrientation(
      desktop: playerDesktopWindowing(),
      fullScreen: next,
      apply: SystemChrome.setPreferredOrientations,
    );
    if (mounted) setState(() => _fullScreen = next);
  }

  /// 小窗：缩小并置顶，再点一次还原到原来的窗口位置。桌面专用。
  Future<void> _toggleMiniWindow() async {
    if (!playerDesktopWindowing()) return;
    if (_miniWindow) {
      final bounds = _savedBounds;
      if (bounds != null) await windowManager.setBounds(bounds);
      await windowManager.setAlwaysOnTop(false);
      if (mounted) setState(() => _miniWindow = false);
      return;
    }
    _savedBounds = await windowManager.getBounds();
    await windowManager.setSize(const Size(480, 270));
    await windowManager.setAlwaysOnTop(true);
    if (mounted) setState(() => _miniWindow = true);
  }

  Future<void> _cast() async {
    final device = await showCastSheet(context);
    if (device == null || !mounted) return;
    try {
      await Dlna.play(device, widget.url, title: widget.title);
      if (!mounted) return;
      setState(() => _castDevice = device);
      _showNotice('正在投屏到 ${device.name}');
    } on DlnaException catch (error) {
      _showNotice('投屏失败：${error.message}');
    }
  }

  Future<void> _stopCast() async {
    final device = _castDevice;
    if (device == null) return;
    try {
      await Dlna.stop(device);
      if (!mounted) return;
      setState(() => _castDevice = null);
      _showNotice('已退出投屏');
    } on DlnaException catch (error) {
      _showNotice('投屏失败：${error.message}');
    }
  }

  Future<void> _screenshot() async {
    try {
      final bytes = await _player.screenshot();
      if (bytes == null) {
        _showNotice('截图失败：内核没有返回画面');
        return;
      }
      final home = Platform.environment['USERPROFILE'] ?? Directory.current.path;
      final dir = Directory('$home${Platform.pathSeparator}Pictures');
      if (!dir.existsSync()) await dir.create(recursive: true);
      final file = File(
        '${dir.path}${Platform.pathSeparator}'
        'lcb-${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(bytes, flush: true);
      _showNotice('截图已保存：${file.path}');
    } on Object catch (error) {
      _showNotice('截图失败：$error');
    }
  }


  void _toggleAspectPanel() => _togglePanel(_PlayerPanel.aspect);

  void _togglePicturePanel() => _togglePanel(_PlayerPanel.picture);

  void _toggleEpisodePanel() => _togglePanel(_PlayerPanel.episodes);

  /// 这条流有没有可切的线路 / 画质 / 音轨：决定选集抽屉里要不要摆轨道区，
  /// 以及只有一集时底栏还要不要留「选集」入口。
  bool get _tracksAvailable => TrackSections.worthShowing(
    choices: _choices,
    lines: widget.lines,
    onLine: widget.onLine == null ? null : _switchLine,
  );

  /// 六个面板共用一个右下角槽位：同时只会开一个，再点同一个就收起来。
  void _togglePanel(_PlayerPanel panel) {
    _hideTimer?.cancel();
    setState(() {
      _controlsVisible = true;
      _panel = _panel == panel ? null : panel;
    });
  }

  void _closePanels() {
    if (_panel == null) return;
    setState(() => _panel = null);
  }

  void _toggleInfoPanel() => _togglePanel(_PlayerPanel.info);

  /// ±10 秒。时长还没报上来时不给落点，所以按钮本身就是灰的（调用方传 null）。
  void _nudge(Duration delta) {
    if (widget.isLive || _duration <= Duration.zero) return;
    final target = _position + delta;
    final landed = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    _seekTo(landed);
    _showNotice(delta.isNegative ? '倒退 10 秒' : '前进 10 秒');
  }

  /// 选集面板点了某一集：交给上层重新解析并开播，和详情页选集的出口一致。
  void _pickEpisode(int index) {
    setState(() => _panel = null);
    if (index == widget.episodeIndex) return;
    widget.onEpisode?.call(index);
  }

  /// 换倍速：点选档位后立即下发并提示当前档位（浮层由底栏自己收起）。
  /// 速度是听得出来的，但不知道自己按到了几倍速才是最难受的。
  void _pickRate(double rate) {
    final snapped = snapPlaybackRate(rate);
    _player.setRate(snapped);
    _showNotice('${formatPlaybackRate(snapped)} 播放');
  }

  /// 长按画面临时快进：按下时记下 mpv 当前倍率，松手（或手势被取消）还原。
  /// 倍率来自 设置 > 播放 > 长按倍速，暂停时不提速。
  void _beginLongPressRate() {
    if (_rateBeforeLongPress != null || !_playing) return;
    _rateBeforeLongPress = _rate;
    unawaited(_player.setRate(widget.longPressRate));
    _showNotice('${formatPlaybackRate(widget.longPressRate)} 快进');
  }

  void _endLongPressRate() {
    final restore = _rateBeforeLongPress;
    if (restore == null) return;
    _rateBeforeLongPress = null;
    unawaited(_player.setRate(restore));
  }

  /// 换画面比例：立即改 `BoxFit`，并通知上层记住。
  void _pickAspect(AspectMode mode) {
    // 比例一改整块画面就变了，面板留着只会挡住它。
    setState(() {
      _aspectFit = mode.slug;
      _panel = null;
    });
    widget.onAspectFit?.call(mode.slug);
  }

  /// 画面调节变了：先下发 mpv 属性（亮度等），再通知上层持久化。
  ///
  /// 每个量都对应一个 mpv 属性（`brightness` / `contrast` / `saturation` /
  /// `hue` / `gamma`），`no` 之外的数值直接 set。gamma 用 `gamma` 属性（mpv
  /// 原生，0 为原始），不套 eq 滤镜字符串——这样恢复默认也简单。
  void _applyAdjust(PictureAdjust next) {
    setState(() => _adjust = next);
    final platform = _player.platform;
    if (platform is NativePlayer) {
      for (final (prop, value) in next.mpvProperties) {
        unawaited(
          platform.command(['set', prop, '$value']).catchError((Object e) {
            debugPrint('LcbPlayer: set $prop failed: $e');
          }),
        );
      }
    }
    widget.onPictureAdjust?.call(next);
  }

  /// 读一次帧率 / 码率，喂给常驻信息浮层。
  ///
  /// 这两个没有对应的 media_kit stream，只能走 mpv 属性。它们要等流真正开始
  /// 解码才有值，所以挂在「分辨率报上来」这件事之后触发；只读一次，之后的
  /// 值对同一集不会变（换集是重新 mount 一个 PlayerPage，会重新触发）。
  void _probeInfo() {
    if (_infoProbed) return;
    _infoProbed = true;
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    unawaited(() async {
      for (final (prop, set) in [
        ('estimated-vf-fps', (String v) => _fps = v),
      ]) {
        try {
          final v = await platform.getProperty(prop);
          if (!mounted) return;
          set(v);
        } catch (e) {
          debugPrint('LcbPlayer: $prop probe failed: $e');
        }
      }
      if (mounted) setState(() {});
    }());
  }

  /// A pick in the skip panel: hand it up to be stored, and adopt it here right
  /// away so a viewer who sets "90 秒" while sitting at 0:05 sees the jump now
  /// rather than at the next episode.
  void _pickSkip(SkipOverride next) {
    final merged = widget.skipGlobal.mergeOverride(next);
    _appliedSkip = merged;
    _clock.updateSkip(merged);
    setState(() => _panel = null);
    widget.onSkip?.call(next);
    _pumpClock();
    _showNotice(
      next.isEmpty
          ? '已恢复跟随全局设置'
          : '已记住本剧：片头 ${_skipSeconds(merged.intro)} · 片尾 ${_skipSeconds(merged.outro)}',
    );
  }

  String _skipSeconds(Duration d) =>
      d <= Duration.zero ? '不跳' : '${d.inSeconds} 秒';

  /// Another line means another URL: the caller resolves it and reopens the
  /// page. The viewer's position rides along so the switch looks like a track
  /// change rather than a restart.
  void _switchLine(int index) {
    if (index == widget.lineIndex) return;
    final carry = ResumePoint(
      positionMs: _position.inMilliseconds,
      totalMs: _duration.inMilliseconds,
    );
    // 不收起抽屉：上层会带着「保持选集打开」重开这一页，新页直接摆出新
    // 线路下的剧集和选中状态。
    widget.onLine?.call(index, carry);
  }

  /// Asks the clock what seek is owed and performs it. Called on every duration
  /// and position event; the clock drops the request once it has been taken, so
  /// this never double-seeks.
  void _pumpClock() {
    final target = _clock.pendingSeek();
    if (target == null) return;
    _player.seek(target);
    // Show where we asked to be, not the frame the player was still painting —
    // the label would otherwise flash 0:00 over a resumed episode.
    _position = target;
    final intro = _clock.skip.introFor(_clock.duration);
    if (intro != null && target == intro) {
      _showNotice('已跳过片头 ${intro.inSeconds} 秒');
    }
  }

  /// 滚轮调音量：向上滚 +5，向下滚 -5，夹在 mpv 的 0-150 里。
  ///
  /// 音量有四个并存入口：画面滚轮（这里）、底栏滑杆（PlayerBar）、方向键
  /// 上下、触屏纵滑。都写回同一个 mpv 音量值、跟着设置持久化，不互相冲突。
  void _nudgeVolume(double dy, {double step = wheelVolumeStep}) {
    final next = steppedVolume(_volume, dy, step: step);
    if (next == _volume) return;
    _player.setVolume(next);
    _showNotice(next <= 0 ? '已静音' : '音量 ${next.round()}');
  }

  /// 竖向拖动调亮度：写进画面调节值（mpv brightness 属性）并持久化，
  /// 和系统屏幕亮度是两回事，和设置页「画面调节」的滑块同源。
  void _nudgeBrightness(double dy) {
    final next = dragBrightness(_adjust.brightness, dy);
    if (next == _adjust.brightness) return;
    _applyAdjust(_adjust.copyWith(brightness: next));
    _showNotice('亮度 ${next > 0 ? '+' : ''}$next');
  }

  /// 一次换集手势的累计位移与「本次已换集」闩锁：一次滑动只换一集，
  /// 抬手后由 [onEpisodeDragEnd] 清零，下一次滑动才能再换。
  double _episodeDrag = 0;
  bool _episodeSwitched = false;

  EpisodeSwitchMode get _episodeSwitchMode => episodeSwitchModeFor(
        verticalEpisodeSwitch: widget.verticalEpisodeSwitch,
        twoFingerEpisodeSwitch: widget.twoFingerEpisodeSwitch,
      );

  /// 累计换集位移，越阈值就走一集（上滑+1 下一集，下滑-1 上一集）。
  void _accumulateEpisodeDrag(double dy) {
    if (_episodeSwitched) return;
    _episodeDrag += dy;
    final step = episodeStepFor(_episodeDrag);
    if (step == 0) return;
    // 本次滑动已越过阈值：无论目标是否合法（首/尾集、单集、没有换集
    // 回调）都消费掉这次手势，避免累计位移残留到反向或下一次滑动。
    _episodeSwitched = true;
    final current = widget.episodeIndex;
    final count = widget.episodes.length;
    if (current == null || count < 2 || widget.onEpisode == null) return;
    final target = current + step;
    if (target < 0 || target >= count) return;
    widget.onEpisode!(target);
  }

  void _onEpisodeDragEnd() {
    _episodeDrag = 0;
    _episodeSwitched = false;
  }

  /// 双指竖向拖动：仅「双指滑动换集」开启时挂接，两指纵滑换集。
  void _onTwoFingerVerticalDrag(double dy) {
    if (_episodeSwitchMode != EpisodeSwitchMode.twoFinger) return;
    _accumulateEpisodeDrag(dy);
  }

  /// 画面竖向拖动：左右半边各管什么由设置里的「播放手势位置」决定。
  /// 「上下滑动换集」且非双指模式时，中央区改走换集，两侧仍调音量/亮度。
  void _onVerticalDrag(PictureVerticalDrag drag) {
    if (_episodeSwitchMode == EpisodeSwitchMode.singleCenter && drag.center) {
      _accumulateEpisodeDrag(drag.dy);
      return;
    }
    switch (gestureTargetFor(widget.gesturePosition, left: drag.left)) {
      case PlayerGestureTarget.volume:
        final next = dragVolume(_volume, drag.dy);
        if (next == _volume) return;
        _player.setVolume(next);
        _showNotice(next <= 0 ? '已静音' : '音量 ${next.round()}');
      case PlayerGestureTarget.brightness:
        _nudgeBrightness(drag.dy);
    }
  }

  void _showNotice(String text) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = text);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  /// The tail cut-off the viewer configured was reached: pause here and let the
  /// shell wrap up (next episode or back out). Marked completed first, because
  /// the caller may dispose this page immediately and we must not record "stopped
  /// 90 seconds before the end" as a resume point.
  void _fireOutro() {
    if (_outroHandled) return;
    _showNotice('已跳过片尾');
    _outroHandled = true;
    _completed = true;
    _player.pause();
    final callback = widget.onOutro;
    if (callback == null) return;
    // Hand over after the current stream event, otherwise the shell's rebuild
    // disposes the player the event is still being read from.
    scheduleMicrotask(() {
      if (mounted) callback();
    });
  }

  /// The stream reached its own end: no tail cut-off was configured, or the
  /// viewer watched past it. Record the episode as finished first — [dispose]
  /// writes that full duration to history instead of a resume point a few
  /// seconds before the end — then let the shell move on.
  ///
  /// Live channels never get here: they have no end, and a reconnect looks
  /// exactly like a completion worth ignoring.
  void _onPlaybackFinished() {
    if (widget.isLive || _finishedHandled || _outroHandled) return;
    _finishedHandled = true;
    _completed = true;
    final callback = widget.onFinished;
    if (callback == null) return;
    // Hand over after the current stream event, otherwise the shell's rebuild
    // disposes the player the event is still being read from.
    scheduleMicrotask(() {
      if (mounted) callback();
    });
  }

  /// Every seek made from the UI goes through here, so a drag that happens
  /// before the timeline is known is held instead of landing on zero.
  void _seekTo(Duration target) {
    _clock.requestSeek(target);
    _pumpClock();
    if (mounted) setState(() {});
  }

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0 Safari/537.36';

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_playing) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      // 面板开着的时候别把控制条一起收走：切线路后新页首帧就带着选集抽屉，
      // 3 秒后底栏消失会让人找不到刚才点过的线路入口。
      if (mounted && _playing && !_seeking && _panel == null) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  /// 键盘动作和滚轮 / 底栏按钮共用同一套实现，避免两处音量或落点算法分叉。
  /// 上方向键对应上滚（dy<0），但键盘一步 10%、滚轮一格 5%，所以显式传
  /// [keyVolumeStep]；±10 秒直接走 [`_nudge`]。
  void _runShortcut(PlayerShortcut shortcut) {
    switch (shortcut) {
      case PlayerShortcut.volumeUp:
        _nudgeVolume(-1, step: keyVolumeStep);
      case PlayerShortcut.volumeDown:
        _nudgeVolume(1, step: keyVolumeStep);
      case PlayerShortcut.seekBack:
        _nudge(const Duration(seconds: -10));
      case PlayerShortcut.seekForward:
        _nudge(const Duration(seconds: 10));
      case PlayerShortcut.miniWindow:
        _toggleMiniWindow();
      case PlayerShortcut.togglePlay:
        _togglePlay();
    }
  }

  Map<ShortcutActivator, VoidCallback> get _shortcutBindings => {
    for (final entry in shortcutBindingsFor(
      miniWindowKey: widget.miniWindowKey,
    ).entries)
      entry.key: () => _runShortcut(entry.value),
    // Esc 不属于播放动作，但播放页是覆盖层：shell 的 Esc 只关搜索，
    // 这里不接就会按了没反应。面板开着先收面板，否则退出播放页。
    const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
    // 焦点在播放页时 shell 的老板键绑定收不到热键，必须在这一层也接一份，
    // 复用 shell 传下来的同一个回调（fire 暂停 + 有窗口能力才 minimize）。
    // 播放页存在即持有焦点，两个绑定互斥，不会重复触发。
    if (widget.onBossKey != null)
      (widget.bossActivator ?? bossKeyActivator): () =>
          widget.onBossKey!.call(),
  };

  void _handleEscape() {
    switch (playerEscapeTarget(panelOpen: _panel != null)) {
      case PlayerEscapeTarget.panel:
        _closePanels();
      case PlayerEscapeTarget.player:
        final close = widget.onClose;
        if (close != null) {
          close();
        } else {
          Navigator.of(context).maybePop();
        }
    }
  }

  void _togglePlay() {
    if (_playing) {
      _player.pause();
    } else {
      _player.play();
    }
    _scheduleHide();
  }

  String get _currentLabel {
    final i = widget.episodeIndex;
    // 单集电影的集名是整串网盘文件名，顶栏副标题显示「正片」即可；
    // 弹幕匹配仍走 _episodeLabel 的原始集名，两件事分开。
    if (widget.episodes.length == 1) return '正片';
    if (i != null && i < widget.episodes.length) return widget.episodes[i];
    return '';
  }

  /// The top bar's main line is the bare title — the episode, resolution and
  /// quality live on the subtitle line, exactly like the original.
  String get _titleLine => widget.title;

  /// The secondary line under the title: `第39集 · 1920×1080 · 1080P`. Each
  /// segment is optional and only joins when it has a value; the resolution
  /// appears once the video has decoded its first frame.
  String get _subtitleLine {
    final parts = <String>[
      if (_currentLabel.isNotEmpty) _currentLabel,
      if (_dw != null && _dh != null) '$_dw×$_dh',
      if (formatQualityLabel(widget.quality).isNotEmpty)
        formatQualityLabel(widget.quality),
    ];
    return parts.join(' · ');
  }

  /// 按原版「信息显示」的角标位置渲染：每一项可以独立钉在四个角。
  List<PlayerInfoFact> _factsFor(String spot) {
    final facts = <PlayerInfoFact>[];
    for (final entry in widget.infoPositions.entries) {
      if (entry.value != spot) continue;
      final label = switch (entry.key) {
        'battery' => '电量',
        'clock' => '当前时间',
        'frameRate' => '视频帧率',
        'resolution' => '分辨率',
        'progress' => '播放进度',
        'speed' => '网速',
        _ => '',
      };
      if (label.isEmpty) continue;
      final now = DateTime.now();
      final value = switch (entry.key) {
        'clock' => '${now.hour.toString().padLeft(2, '0')}:'
            '${now.minute.toString().padLeft(2, '0')}',
        'frameRate' => formatFrameRate(_fps),
        'resolution' => formatResolution(_dw, _dh),
        'progress' => widget.isLive ? '直播中' : '${_mmss(_position)} / ${_mmss(_duration)}',
        _ => null, // 桌面没有电量/网速读数，显示 -- 而不是编造。
      };
      facts.add(PlayerInfoFact(label, value));
    }
    return facts;
  }

  Widget _infoCorner(String spot) {
    final facts = _factsFor(spot);
    if (facts.isEmpty) return const SizedBox.shrink();
    final left = spot == 'topLeft' || spot == 'bottomLeft';
    final top = spot == 'topLeft' || spot == 'topRight';
    return Positioned(
      top: top ? 76 : null,
      // 和底栏用同一份 inset：右下角的信息读数要跟着底栏一起抬起来，
      // 否则竖屏时会被系统导航栏压掉。
      bottom: top ? null : 110 + MediaQuery.viewPaddingOf(context).bottom,
      left: left ? 24 : null,
      right: left ? null : 24,
      child: IgnorePointer(
        child: PlayerInfoOverlay(facts: facts, live: widget.isLive),
      ),
    );
  }

  /// The caller may hand in a different skip rule mid-session (the viewer set
  /// this work's intro from the panel, and the shell saved it). The clock has to
  /// adopt it — but [PlaybackClock.updateSkip] keeps the resume point untouched,
  /// so this never yanks a viewer back to where they stopped.
  @override
  void didUpdateWidget(PlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _mergedSkip;
    if (next != _appliedSkip) {
      _appliedSkip = next;
      _clock.updateSkip(next);
    }
    if (oldWidget.url != widget.url) {
      // Same state object, new stream: nothing about the old timeline carries
      // over, so drop the panels rather than leaving stale choices on screen.
      _panel = null;
      // 换集就是换一集弹幕：把上一集的留在这儿会让画面继续飘上一集的字。
      _danmaku = const [];
      _danmakuAsked = false;
      _danmakuNote = null;
      if (_danmakuOn) unawaited(_loadDanmaku());
      // 换集就是换一集的外挂字幕与次字幕：上一集的轨号在这条流里没有意义。
      _externalPath = widget.initialSubtitleFile;
      _externalLabel = null;
      _externalAttached = false;
      _secondaryText = '';
      _secondaryId = null;
    }
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    _watchTimer = null;
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    final notice = widget.preloadNotice;
    if (notice != null && _preloadNoticeListener != null) {
      notice.removeListener(_preloadNoticeListener!);
    }
    // 正常退出先清 active 标记；先发请求再拆播放器，让写标记 / 清标记的
    // 顺序在 Store 那边也能保证。
    final codecKey = widget.codecKey;
    if (codecKey != null && codecKey.isNotEmpty) {
      unawaited(widget.onPlaybackEnd?.call(codecKey));
    }
    if (_bossListener != null) {
      widget.bossKey?.removeListener(_bossListener!);
    }
    _hideTimer?.cancel();
    _noticeTimer?.cancel();
    _aiTimer?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferSub?.cancel();
    _videoParamsSub?.cancel();
    _playingSub?.cancel();
    _volumeSub?.cancel();
    _rateSub?.cancel();
    _tracksSub?.cancel();
    _trackSub?.cancel();
    _subtitleSub?.cancel();
    _errorSub?.cancel();
    _completedSub?.cancel();
    // Report the final position before tearing the player down; this is the
    // single reliable moment to capture where the user left off. Skip it when
    // the timeline moved under us — that position belongs to an ad segment or
    // another cut, and writing it would resume the viewer in the wrong place.
    // 直播没有「看到哪儿」这回事；频道地址下次还会变，写进历史只会留下
    // 一条点进去播不了的记录。
    if (!widget.isLive) {
      if (_clock.recordable) {
        // A tail cut-off means the viewer is done with this episode: record the
        // full duration so the store treats it as watched instead of offering a
        // resume point ninety seconds before the credits.
        widget.onProgress?.call(_completed ? _duration : _position, _duration);
      } else {
        debugPrint(
          'LcbPlayer: dropped position $_position/$_duration '
          '(timeline changed during playback)',
        );
      }
    }
    widget.onPrefs?.call(_volume.round(), _rate);
    // A landscape lock is scoped to this route; leaving in landscape must not
    // pin the rest of the app sideways. Desktop is never rotation-locked.
    if (!playerDesktopWindowing()) {
      SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    }
    _awake.release();
    _player.dispose();
    _shortcutFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 打不开的时候控制条如果正好自动隐藏了，错误浮层又盖住了整块画面，
    // 用户就只剩下「重试 / 下一集」，连返回都摸不到。失败时把常驻控件
    // 钉回来，等下一集真正开了（duration 到了会清掉 _openError）再恢复自动隐藏。
    final chromeVisible = _controlsVisible || _openError != null;
    // 平台能力快照：一次判定，全 build 复用。取代散落的 !Platform.isAndroid
    // 排除式判断，iOS/Web 不再被误当成有 window_manager 的桌面端。
    final platform = detectLcbPlatform();
    final windowing = platform.windowManagement;
    // 竖屏时系统导航栏浮在画面最下面（Android 默认 edgeToEdge，播放页又是
    // 没有 SafeArea 的全屏路由），底栏与贴底浮层必须自己让开，否则进度条和
    // 按钮行正好缩进导航栏底下。沉浸全屏时该值为 0，横屏不会多出空白。
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    // 播放页盖在 shell 之上，焦点必须落在这里，方向键才不会被 shell 的
    // Ctrl+K / Esc 绑定吃掉。这里用显式 requestFocus（initState 里）而不是
    // autofocus：shell 与 player 同属一个 FocusScope，而 autofocus 每个 Scope
    // 只兑现一次，先挂载的 shell 占掉名额后，播放页的 autofocus 会被忽略。
    // CallbackShortcuts 必须在 Focus 外层：它只把绑定注册到后代 Focus 节点。
    return CallbackShortcuts(
      bindings: _shortcutBindings,
      child: Focus(
        focusNode: _shortcutFocus,
        child: Scaffold(
          backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Video(
              controller: _controller,
              controls: NoVideoControls,
              fit: AspectMode.parse(_aspectFit).boxFit,
              subtitleViewConfiguration: LcbSubtitleStyle.of(
                widget.subtitleSize,
              ),
            ),
          ),
          // 缓冲指示放在画面正中央，不再占底栏宽度——底栏那一圈曾被滚动栏
          // 挤到可视区外，连字幕键一起挡掉。失败态 (_openError) 交给下面的
          // PlaybackErrorOverlay 独占中央，不叠转圈。IgnorePointer 保证它
          // 不吃点击和手势。
          if (_buffering && _openError == null)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ),
          // 弹幕压在画面上、控制条之下：开关关掉或者没要到时这一层根本不存在，
          // 不留一个透明的空壳在上面对着手势层捣乱。
          if (_danmakuOn && _danmaku.isNotEmpty)
            DanmakuLayer(
              comments: _danmaku,
              position: _position,
              playing: _playing,
              blockTop: widget.danmakuBlockTop,
              blockBottom: widget.danmakuBlockBottom,
              fontSize: _danmakuFontSize,
              opacity: _danmakuOpacity,
            ),
          // 次字幕：mpv 把它当成第二条轨，文字从 `secondary-sub-text` 报过来，
          // 这里照主字幕的字号画在画面上方，和主字幕组成双语对照。
          if (_aiText.isNotEmpty || _secondaryText.isNotEmpty)
            Positioned(
              top: 84,
              left: 24,
              right: 24,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Text(
                      _aiText.isNotEmpty ? _aiText : _secondaryText,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: LcbSubtitleStyle.secondaryOf(widget.subtitleSize),
                    ),
                  ),
                ),
              ),
            ),
          // 整屏手势层，压在控制条之下（按钮仍优先命中）。音量有四个入口：
          // 画面滚轮（一格 5%）、底栏滑杆、方向键上下、触屏纵滑；滚轮在有
          // 滚轮/触控板的平台注册，触屏设备本来就不会收到滚轮事件。
          Positioned.fill(
            child: PictureGestureArea(
              onTap: _toggleControls,
              onScroll: platform.wheelVolume ? _nudgeVolume : (_) {},
              // 桌面无边框窗口：画面拖拽移动窗口；纵滑调参与长按倍速是触屏
              // 手势，桌面端一律不注册，避免拖窗口时误触发。
              desktop: windowing,
              onPanStart: windowing
                  ? () => windowManager.startDragging()
                  : null,
              onVerticalDrag:
                  platform.touchGestures ? _onVerticalDrag : null,
              // 双指换集只在触屏且开关打开时挂接；桌面端纵滑都让给拖窗口。
              onTwoFingerVerticalDrag:
                  platform.touchGestures &&
                          _episodeSwitchMode == EpisodeSwitchMode.twoFinger
                      ? _onTwoFingerVerticalDrag
                      : null,
              onEpisodeDragEnd: platform.touchGestures ? _onEpisodeDragEnd : null,
              // 双击全平台对称：小窗态还原，普通态切全屏。桌面切窗口边框，
              // 移动端切系统栏并锁横屏；小窗只有桌面才有。
              onDoubleTap:
                  _miniWindow ? _toggleMiniWindow : _toggleFullScreen,
              onLongPressStart:
                  platform.touchGestures ? _beginLongPressRate : () {},
              onLongPressEnd:
                  platform.touchGestures ? _endLongPressRate : () {},
            ),
          ),
          // 打不开的时候把原因和能做的动作摆在画面中间；控制条仍在上面一层，
          // 所以「返回」和「切换线路」都还能用。
          if (_openError != null)
            Positioned.fill(
              child: PlaybackErrorOverlay(
                raw: _openError!,
                isLive: widget.isLive,
                retrying: _retrying,
                onRetry: _retryOpen,
                onCopyDetails: _copyPlaybackDiagnostics,
                onOpenCatPanel: _catPanelAction(),
                onSwitchLine: widget.lines.length > 1 && _tracksAvailable
                    ? _toggleEpisodePanel
                    : null,
              ),
            ),
          // 规格徽章只在设置允许、且这一集真的打开时出现；打不开时标题里
          // 就算带 HDR 也不画，免得失败画面上挂一枚假的规格标。
          // 「随播放控件」打开时还跟控制条一起隐。
          if (widget.badgeItem != null)
            Positioned(
              top: 118,
              left: 24,
              child: IgnorePointer(
                child: SizedBox(
                  width: 240,
                  height: 32,
                  child: MediaBadgeRow(
                    item: widget.badgeItem!,
                    settings: StoreScope.of(context).settings,
                    location: MediaBadgeLocation.player,
                    controlsVisible: chromeVisible,
                    playbackOk: _openError == null,
                  ),
                ),
              ),
            ),
          if (_notice != null)
            Positioned(
              top: 76,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xB3000000),
                      borderRadius: BorderRadius.circular(LcbRadius.sheet),
                    ),
                    child: Text(
                      _notice!,
                      style: const TextStyle(fontSize: LcbType.bodyLarge, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: PlayerTopBar(
              title: _titleLine,
              subtitle: _subtitleLine,
              onClose: widget.onClose,
              visible: chromeVisible,
              iconMode: widget.buttonsIcon,
              layout: widget.buttonLayout,
              onKernel: () => showKernelDialog(context),
              hardware: _decoderMode != 'software',
              onToggleHardware: _toggleDecoder,
              onIntro: _setIntroEnd,
              onSkipSettings: _toggleSkipPanel,
              onOutro: _setOutroLength,
              onComments: _showComments,
              onDiagnose: _showDiagnose,
              maximized: _maximized,
              windowing: windowing,
              onDragWindow: windowing
                  ? () => windowManager.startDragging()
                  : null,
              // 标题区双击全平台对称：小窗还原，否则切全屏。与画面双击一致。
              onToggleFullScreen: () async {
                if (_miniWindow) {
                  await _toggleMiniWindow();
                } else {
                  await _toggleFullScreen();
                }
              },
            ),
          ),
          // 常驻信息浮层：选中的信息钉在画面右上角，不随操作菜单隐藏（原版
          // 「信息显示」）。控制条消失时它还在，所以放在 _TopBar 之后、不受
          // visible 约束。
          ...[
            _infoCorner('topLeft'),
            _infoCorner('topRight'),
            _infoCorner('bottomLeft'),
            _infoCorner('bottomRight'),
          ],
          // 迷你进度条：画面最底下一根细线，蓝色=已播、浅蓝=已缓冲，常驻。
          if (widget.miniProgress && !widget.isLive)
            Positioned(
              left: 0,
              right: 0,
              bottom: bottomInset,
              child: IgnorePointer(
                child: MiniProgressBar(
                  position: _position,
                  buffer: _buffer,
                  duration: _duration,
                ),
              ),
            ),
          // Tapping anywhere outside the panel closes it; it sits under the
          // panel but over the video, so the bar below keeps working. One layer
          // for all six: whichever is up, a click outside puts it away.
          if (_panel != null)
            Positioned.fill(
              child: ClickGestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closePanels,
              ),
            ),
          if (_panel == _PlayerPanel.subtitle)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: SubtitlePanel(
                choices: _choices,
                onSubtitle: (t) => _setSubtitle(t.id),
                externalSubtitleLabel: _externalLabel,
                onPickSubtitleFile: _pickSubtitleFile,
                onSearchSubtitles: _searchSubtitles,
                aiOn: _aiOn,
                onToggleAi: _toggleAiTranslation,
                onClearSubtitleFile: _externalLabel == null
                    ? null
                    : _clearSubtitleFile,
              ),
            ),
          if (_panel == _PlayerPanel.info)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: InfoPanel(
                positions: widget.infoPositions,
                onChanged: (value) =>
                    widget.onInfoPositionsChanged?.call(value),
                miniProgress: widget.miniProgress,
                onMiniProgress: (value) =>
                    widget.onMiniProgressChanged?.call(value),
              ),
            ),
          if (_panel == _PlayerPanel.danmaku)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: DanmakuPanel(
                on: _danmakuOn,
                onToggle: _toggleDanmaku,
                blockTop: widget.danmakuBlockTop,
                onBlockTop: (value) => widget.onDanmakuBlockTop?.call(value),
                blockBottom: widget.danmakuBlockBottom,
                onBlockBottom: (value) =>
                    widget.onDanmakuBlockBottom?.call(value),
                opacity: _danmakuOpacity,
                onOpacity: (value) =>
                    setState(() => _danmakuOpacity = value),
                fontSize: _danmakuFontSize,
                onFontSize: (value) =>
                    setState(() => _danmakuFontSize = value),
                hasSource: widget.danmakuSources.isNotEmpty,
              ),
            ),
          if (_panel == _PlayerPanel.skip)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: SkipPanel(
                global: widget.skipGlobal,
                own: widget.skipOverride,
                effective: _clock.skip,
                enabled: widget.skipEnabled,
                onPicked: _pickSkip,
              ),
            ),
          if (_panel == _PlayerPanel.aspect)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: AspectPanel(
                mode: AspectMode.parse(_aspectFit),
                onMode: _pickAspect,
              ),
            ),
          if (_panel == _PlayerPanel.picture)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: PicturePanel(
                adjust: _adjust,
                onAdjust: _applyAdjust,
              ),
            ),
          if (_panel == _PlayerPanel.episodes)
            Positioned(
              right: 20,
              bottom: 132 + bottomInset,
              child: EpisodePanel(
                episodes: widget.episodes,
                currentIndex: widget.episodeIndex ?? -1,
                onPick: _pickEpisode,
                settings: StoreScope.of(context).settings,
                initialTracksExpanded: _expandTracksOnOpen,
                // 线路 / 画质 / 声音和剧集放在同一个抽屉里：它们都属于
                // 「这一集从哪儿播」。没有可切的内容时不摆这一块。
                tracks: _tracksAvailable
                    ? TrackSections(
                        choices: _choices,
                        lines: widget.lines,
                        lineIndex: widget.lineIndex,
                        onLine: widget.onLine == null ? null : _switchLine,
                        onVideo: (t) => _setVideo(t.id),
                        onAudio: (t) => _setAudio(t.id),
                      )
                    : null,
              ),
            ),
          PlayerBar(
            bottomInset: bottomInset,
            playing: _playing,
            position: _position,
            duration: _duration,
            live: widget.isLive,
            rate: _rate,
            visible: chromeVisible,
            onTogglePlay: _togglePlay,
            onSeekStart: () => setState(() => _seeking = true),
            onSeekEnd: () {
              _seeking = false;
              final total = _duration.inMilliseconds;
              if (total <= 0) return; // bar is disabled; nothing to land on
              _seekTo(Duration(milliseconds: (_seekValue * total).round()));
              _scheduleHide();
            },
            onSeekChanged: (v) => _seekValue = v,
            onRateChanged: _pickRate,
            onSubtitle: _toggleSubtitlePanel,
            subtitleOpen: _panel == _PlayerPanel.subtitle,
            onDanmaku: _toggleDanmakuPanel,
            danmakuOn: _danmakuOn,
            danmakuAsking: _danmakuLoading,
            iconMode: widget.buttonsIcon,
            layout: widget.buttonLayout,
            volume: _volume,
            onVolumeChanged: (value) => _player.setVolume(value),
            onMiniWindow: playerDesktopWindowing() ? _toggleMiniWindow : null,
            onFullScreen: _toggleFullScreen,
            onScreenshot: _screenshot,
            miniWindow: _miniWindow,
            fullScreen: _fullScreen,
            onAspect: _toggleAspectPanel,
            aspectOpen: _panel == _PlayerPanel.aspect,
            onPicture: _togglePicturePanel,
            pictureOpen: _panel == _PlayerPanel.picture,
            onInfo: _toggleInfoPanel,
            infoOpen: _panel == _PlayerPanel.info,
            onEpisodes: _toggleEpisodePanel,
            episodesOpen: _panel == _PlayerPanel.episodes,
            episodeCount: widget.episodes.length,
            hasTracks: _tracksAvailable,
            onSkipPanel: _toggleSkipPanel,
            // 投屏中再点一次底栏投屏键即退出投屏（画面面板里的那行已移除）。
            onCast: _castDevice != null ? _stopCast : _cast,
            casting: _castDevice != null,
            onBack10: _duration > Duration.zero
                ? () => _nudge(const Duration(seconds: -10))
                : null,
            onForward10: _duration > Duration.zero
                ? () => _nudge(const Duration(seconds: 10))
                : null,
            onNext: _hasNext
                ? () => widget.onEpisode!(widget.episodeIndex! + 1)
                : null,
            onPrev: (widget.episodeIndex != null && widget.episodeIndex! > 0)
                ? () => widget.onEpisode!(widget.episodeIndex! - 1)
                : null,
          ),
        ],
      ),
        ),
      ),
    );
  }
}

/// The top-left header: a bare back arrow plus the title and an optional
/// second line. The original keeps no dark gradient strip here — the text sits
/// directly on the video with a soft shadow for legibility — so the video runs
/// all the way up underneath it.
/// 原版顶栏：左边是返回箭头 + 标题 + 「第N集 · 分辨率 · 画质」，右边是
/// `MPV ⚡ |< >> >| 💬` 加窗口按钮。整条只在控制条显示时出现。
/// 原版顶栏六项，实测自 BieCuiLe 播放窗口：
/// `MPV`(播放内核) / 闪电(硬解开关) / |<(把当前点设为片头结束) /
/// 紫色 >>(自动跳过片头片尾设置) / >|(把当前剩余设为片尾长度) / 评论抽屉。
/// 竖屏只保留紫色的自动跳过入口；其余在设置页或详情页有对应入口。
/// 操作按钮跟随「播放页按钮样式」：图标模式下是图标，文字模式下是短标签。
class PlayerTopBar extends StatelessWidget {
  const PlayerTopBar({
    super.key,
    required this.title,
    required this.onClose,
    required this.visible,
    required this.onKernel,
    required this.hardware,
    required this.onToggleHardware,
    required this.onIntro,
    required this.onSkipSettings,
    required this.onOutro,
    required this.onComments,
    required this.onDiagnose,
    required this.maximized,
    required this.windowing,
    this.onDragWindow,
    this.onToggleFullScreen,
    this.subtitle,
    this.iconMode = true,
    this.layout = PlayerButtonLayout.defaults,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onClose;
  final bool visible;
  final VoidCallback onKernel;
  final bool hardware;
  final VoidCallback onToggleHardware;
  final VoidCallback onIntro;
  final VoidCallback onSkipSettings;
  final VoidCallback onOutro;
  final VoidCallback onComments;
  final VoidCallback onDiagnose;
  final bool maximized;
  final bool windowing;

  /// 「播放页按钮样式」：false 时顶栏操作按钮显示文字，true 时显示图标。
  final bool iconMode;

  /// 播放页按钮布局：顶栏按钮的顺序与显隐（`layout.top`）。
  final PlayerButtonLayout layout;

  /// 桌面端拖动标题区移动无边框窗口；手机端为 null，标题不拦截手势。
  final VoidCallback? onDragWindow;

  /// 双击标题区切全屏 / 还原小窗，全平台对称（移动端走系统栏+转向）。
  final VoidCallback? onToggleFullScreen;

  /// 顶栏操作按钮按「播放页按钮布局」渲染：顺序与显隐都来自 `layout.top`。
  /// 竖屏沿用原有收敛规则，只保留「跳过片头片尾」；其余项在设置页或详情页
  /// 仍有入口，不为竖屏硬塞一排按钮。
  List<Widget> _actionButtons(bool phone, double iconGap, double actionLead) {
    final widgets = <Widget>[];
    var lastId = '';
    for (final id in layout.top) {
      if (phone && id != 'skip') continue;
      Widget? button;
      switch (id) {
        case 'kernel':
          button = ClickGestureDetector(
            key: const ValueKey('player-kernel'),
            behavior: HitTestBehavior.opaque,
            onTap: onKernel,
            child: const Text(
              'MPV',
              style: TextStyle(
                fontSize: LcbType.caption,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                shadows: [
                  Shadow(color: Color(0x99000000), blurRadius: 4),
                ],
              ),
            ),
          );
        case 'decoder':
          button = _TopIcon(
            key: const ValueKey('player-hardware'),
            icon: hardware ? Icons.bolt : Icons.offline_bolt,
            label: hardware ? '硬解' : '软解',
            tooltip: hardware ? '硬解已开，点击关闭' : '硬解已关，点击开启',
            iconMode: iconMode,
            onTap: onToggleHardware,
          );
        case 'intro':
          button = _TopIcon(
            key: const ValueKey('player-intro'),
            icon: Icons.skip_previous,
            label: '片头',
            tooltip: '片头：把当前点设为片头结束',
            iconMode: iconMode,
            onTap: onIntro,
          );
        case 'skip':
          button = _TopIcon(
            key: const ValueKey('player-skip'),
            icon: Icons.fast_forward,
            label: '跳过片头片尾',
            tooltip: '自动跳过片头片尾',
            color: const Color(0xFFC8B6FF),
            iconMode: iconMode,
            onTap: onSkipSettings,
          );
        case 'outro':
          button = _TopIcon(
            key: const ValueKey('player-outro'),
            icon: Icons.skip_next,
            label: '片尾',
            tooltip: '片尾：把当前剩余设为片尾长度',
            iconMode: iconMode,
            onTap: onOutro,
          );
        case 'comments':
          button = _TopIcon(
            key: const ValueKey('player-comments'),
            icon: Icons.chat_bubble,
            label: '评论',
            tooltip: '评论',
            iconMode: iconMode,
            onTap: onComments,
          );
        case 'diagnose':
          button = _TopIcon(
            key: const ValueKey('player-diagnose'),
            icon: Icons.medical_information,
            label: 'AI 诊断',
            tooltip: 'AI 播放诊断',
            iconMode: iconMode,
            onTap: onDiagnose,
          );
        default:
          button = null;
      }
      if (button == null) continue;
      final gap = widgets.isEmpty
          ? 0.0
          : (lastId == 'kernel' ? actionLead : iconGap);
      if (gap > 0) widgets.add(SizedBox(width: gap));
      widgets.add(button);
      lastId = id;
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    // The player is a standalone full-screen route, not the shell, so it does
    // not inherit the shell's SafeArea. Without the top inset the title sits
    // under the phone's status bar/icons.
    final topInset = MediaQuery.paddingOf(context).top;
    final phone = shellUsesBottomNav(MediaQuery.sizeOf(context).width);
    // Title must yield to the action cluster: on a phone even a 7-character
    // name pushed the six original buttons past the right edge. Expanded gives
    // the title whatever is left and ellipsises it instead of moving buttons.
    final leadingPad = phone ? 16.0 : 20.0;
    final titleGap = phone ? 8.0 : 12.0;
    final iconGap = phone ? 6.0 : 10.0;
    final actionLead = phone ? 8.0 : 14.0;
    final trailingPad = phone ? 8.0 : 12.0;
    final actions = _actionButtons(phone, iconGap, actionLead);
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !visible,
        child: Padding(
          padding: EdgeInsets.fromLTRB(leadingPad, topInset + 10, 0, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _BackArrow(
                onTap: onClose ?? () => Navigator.of(context).maybePop(),
              ),
              SizedBox(width: titleGap),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // 桌面标题区即窗口拖动把手；手机端不注册，避免吃掉点击。
                  onPanStart: onDragWindow == null ? null : (_) => onDragWindow!(),
                  // 双击切全屏全平台对称，不依赖能否拖窗。
                  onDoubleTap: onToggleFullScreen,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: phone ? double.infinity : 480,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: LcbType.section,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: Color(0x99000000), blurRadius: 4),
                            ],
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: LcbType.caption,
                              color: Color(0xFFE0E0E4),
                              shadows: [
                                Shadow(color: Color(0x99000000), blurRadius: 4),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: phone ? 8 : 0),
              Padding(
                padding: EdgeInsets.only(right: trailingPad),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...actions,
                    if (windowing) ...[
                      if (actions.isNotEmpty) SizedBox(width: actionLead),
                      _SmallWinButton(
                        icon: Icons.remove,
                        tooltip: '最小化',
                        onTap: () => windowManager.minimize(),
                      ),
                      _SmallWinButton(
                        icon: maximized ? Icons.filter_none : Icons.crop_square,
                        tooltip: maximized ? '还原' : '最大化',
                        onTap: () async {
                          if (await windowManager.isMaximized()) {
                            await windowManager.unmaximize();
                          } else {
                            await windowManager.maximize();
                          }
                        },
                      ),
                      _SmallWinButton(
                        icon: Icons.close,
                        tooltip: '关闭',
                        danger: true,
                        onTap: () => windowManager.close(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopIcon extends StatefulWidget {
  const _TopIcon({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.color = Colors.white,
    this.iconMode = true,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;
  final bool iconMode;

  @override
  State<_TopIcon> createState() => _TopIconState();
}

class _TopIconState extends State<_TopIcon> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fg = _hover ? Colors.white : widget.color;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: ClickGestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            height: 28,
            constraints: BoxConstraints(minWidth: widget.iconMode ? 24 : 28),
            padding: EdgeInsets.symmetric(horizontal: widget.iconMode ? 0 : 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? const Color(0x33FFFFFF) : Colors.transparent,
              borderRadius: BorderRadius.circular(LcbRadius.chip),
            ),
            child: widget.iconMode
                ? Icon(widget.icon, size: 17, color: fg)
                : Text(
                    widget.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: LcbType.caption,
                      fontWeight: FontWeight.w600,
                      color: fg,
                      shadows: const [
                        Shadow(color: Color(0x99000000), blurRadius: 4),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _SmallWinButton extends StatefulWidget {
  const _SmallWinButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_SmallWinButton> createState() => _SmallWinButtonState();
}

class _SmallWinButtonState extends State<_SmallWinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: ClickGestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 38,
            height: 30,
            color: _hover
                ? (widget.danger
                    ? const Color(0xFFE81123)
                    : const Color(0x33FFFFFF))
                : Colors.transparent,
            child: Icon(widget.icon, size: 14, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// A bare, background-less back arrow that lights up on hover — the original
/// has no round plate around it, unlike the bottom bar's round buttons.
class _BackArrow extends StatefulWidget {
  const _BackArrow({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_BackArrow> createState() => _BackArrowState();
}

class _BackArrowState extends State<_BackArrow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClickGestureDetector(
        onTap: widget.onTap,
        child: Icon(
          Icons.arrow_back,
          size: 24,
          color: _hover ? Colors.white : const Color(0xFFE8E8EC),
        ),
      ),
    );
  }
}

/// The dark bottom strip: seek bar, play/pause, time, step controls, rate and
/// volume.

String _mmss(Duration d) {
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
