import 'dart:async' show unawaited;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/app_info.dart';
import '../../core/platform_info.dart';
import '../../core/theme.dart';
import '../../services/app_update.dart';
import '../../services/github_mirrors.dart';
import '../../services/release_installer.dart';
import 'lcb_dialog_shell.dart';
import '../../services/system_browser.dart' show openInSystemBrowser;
import '../../services/tvbox_controller.dart' show tvboxController;
import 'notice_dialog.dart' show showLcbNoticeDialog;
import 'remote_dialog_scope.dart';
import 'release_notes.dart' show releaseNotesView;
import 'shell_bottom_nav.dart' show shellUsesBottomNav;

/// The update dialog and the site picker collapse at the same width, so a
/// phone sees the same dialog width in both. Reuse the measured predicate
/// instead of a second platform check (widget tests always see
/// `Platform.isAndroid == false` but can set a 375px viewport).
bool updateDialogIsCompact(double width) => shellUsesBottomNav(width);

/// Explains what 下载更新 actually does on this platform. Windows/Android
/// download in-app and apply the release automatically; every other platform
/// still opens the browser. Kept separate from the dialog so each branch can
/// be asserted without rendering the whole shell.
String downloadHintFor(LcbPlatform platform) {
  const tail = '「复制官方下载地址」是复制原始下载链接。';
  return switch (platform) {
    LcbPlatform.windows =>
      '「下载更新」会自动下载并重启应用完成更新；$tail',
    LcbPlatform.android =>
      '「下载更新」会自动下载并调起系统安装器完成更新；$tail',
    _ => '「下载更新」会在浏览器中打开当前平台的安装包；$tail',
  };
}

/// The original's 版本更新 dialog: notes, 下载更新 / 复制官方下载地址,
/// and a 不再提示 box that silences one specific version.
///
/// [installer] and [onDesktopRestart] are injectable so tests can drive the
/// whole download flow without touching the network, an installer or exit(0).
/// Production leaves them null: the dialog builds a platform installer and
/// closes the window + exits only after a verified download is ready to apply.
Future<void> showUpdateDialog(
  BuildContext context,
  UpdateCheckResult result, {
  required String skippedVersion,
  required Future<void> Function(String version) onSkip,
  ReleaseInstaller? installer,
  Future<void> Function()? onDesktopRestart,
}) async {
  if (!result.ok) {
    await showLcbNoticeDialog(
      context: context,
      title: '版本更新',
      message: result.error ?? '检查失败',
    );
    return;
  }
  await showRemoteDialog<void>(
    context: context,
    barrierColor: const Color(0x78000000),
    builder: (_) => _UpdateDialog(
      result: result,
      skippedVersion: skippedVersion,
      onSkip: onSkip,
      installer: installer,
      onDesktopRestart: onDesktopRestart,
    ),
  );
}

/// Production desktop handoff: close the managed window, then exit so the
/// detached updater can overwrite the executable and relaunch it.
///
/// 先把 TVBox 兼容环境停干净：模拟器与 adb 跑在 AppData 的插件目录里，
/// 不归更新脚本的安装目录清理管；留着会被新版当作在线实例复用，guest 异
/// 常时就会卡在「播放代理 9978 未就绪」。更新脚本还按插件目录兜底清一次。
Future<void> defaultDesktopRestart() async {
  try {
    if (tvboxController.host.paths.isInstalled) {
      await tvboxController.stop().timeout(const Duration(seconds: 10));
    }
  } on Object {
    // 停不下来也要让更新继续；更新脚本里的清理会兜底。
  }
  await windowManager.close();
  exit(0);
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.result,
    required this.skippedVersion,
    required this.onSkip,
    this.installer,
    this.onDesktopRestart,
  });

  final UpdateCheckResult result;
  final String skippedVersion;
  final Future<void> Function(String version) onSkip;
  final ReleaseInstaller? installer;
  final Future<void> Function()? onDesktopRestart;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

/// What the action row shows while an in-app update is in flight.
enum _UpdatePhase { idle, downloading, done }

class _UpdateDialogState extends State<_UpdateDialog> {
  // The two phone buttons share one row: Material's default 24px horizontal
  // padding pushes 复制官方下载地址 onto a second line at 375px, and its
  // 40px height/14px label dwarf the other controls in this dialog.
  static final ButtonStyle _rowButtonStyle = ButtonStyle(
    padding: WidgetStateProperty.all(
      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    ),
    minimumSize: WidgetStateProperty.all(const Size(0, 34)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: WidgetStateProperty.all(const TextStyle(fontSize: LcbType.caption)),
  );

  late bool _silence = widget.skippedVersion == widget.result.release!.version;

  _UpdatePhase _phase = _UpdatePhase.idle;
  double _progress = 0;
  bool _cancelled = false;
  String? _status;

  /// Set from [ReleaseInstaller.lastDownloadReused] after a cached file is
  /// applied. The terminal status then says the local package was reused, so
  /// an instant "download" is not mistaken for a failed or skipped step.
  bool _reusedCached = false;

  late final ReleaseInstaller _installer =
      widget.installer ?? ReleaseInstaller(platform: detectLcbPlatform());

  /// Remembered so "继续安装" can reuse the already verified APK after the
  /// user comes back from the system install-consent settings page.
  ReleaseAsset? _lastAsset;
  bool _needConsent = false;

  /// True only where the app can download and install in-app. Other platforms
  /// keep the original browser fallback even when a matching asset exists.
  bool get _canInstallInApp {
    final platform = detectLcbPlatform();
    return platform == LcbPlatform.windows || platform == LcbPlatform.android;
  }

  Future<void> _startInstall(ReleaseAsset asset) async {
    _lastAsset = asset;
    setState(() {
      _phase = _UpdatePhase.downloading;
      _progress = 0;
      _cancelled = false;
      _status = null;
      _reusedCached = false;
    });
    final outcome = await _installer.install(
      asset,
      onProgress: (value) {
        if (mounted) setState(() => _progress = value.fraction);
      },
      isCancelled: () => _cancelled,
    );
    if (!mounted) return;
    _reusedCached = _installer.lastDownloadReused;
    await _handleOutcome(outcome);
  }

  /// Reuses the verified APK cached by [ReleaseInstaller] after the user
  /// grants the install-consent permission, so returning from Settings does
  /// not download the release a second time.
  Future<void> _retryInstall() async {
    setState(() {
      _phase = _UpdatePhase.downloading;
      _cancelled = false;
      _status = null;
    });
    var outcome = await _installer.retryInstall();
    // The cached APK is gone (e.g. the OS cleaned the downloads dir): fall
    // back to a fresh download instead of leaving the user with a dead button.
    if (outcome == ReleaseInstallOutcome.failed && _lastAsset != null) {
      outcome = await _installer.install(
        _lastAsset!,
        onProgress: (value) {
          if (mounted) setState(() => _progress = value.fraction);
        },
        isCancelled: () => _cancelled,
      );
    }
    if (!mounted) return;
    await _handleOutcome(outcome);
  }

  Future<void> _handleOutcome(ReleaseInstallOutcome outcome) async {
    // Cancelling returns to the idle actions instead of closing the dialog;
    // the user may still copy the link or retry.
    if (outcome == ReleaseInstallOutcome.cancelled) {
      setState(() {
        _phase = _UpdatePhase.idle;
        _needConsent = false;
      });
      return;
    }
    if (outcome == ReleaseInstallOutcome.restarting) {
      // The desktop updater is already waiting for this process to exit.
      // Show the message for one frame, then hand off to desktop restart.
      setState(() {
        _phase = _UpdatePhase.done;
        _needConsent = false;
        _status = _reusedCached
            ? '已有安装包，即将重启完成更新'
            : '下载完成，即将重启完成更新';
      });
      final restart = widget.onDesktopRestart ?? defaultDesktopRestart;
      await restart();
      return;
    }
    // Take the user to the exact system toggle instead of explaining where
    // to find it. The APK stays cached so "继续安装" needs no re-download.
    if (outcome == ReleaseInstallOutcome.needConsent) {
      final opened = await _installer.openInstallPermissionSettings();
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.done;
        _needConsent = true;
        _status = opened
            ? '已打开系统设置，请允许本应用安装未知应用，返回后点「继续安装」'
            : '请到系统设置里找到本应用，允许安装未知应用，然后点「继续安装」';
      });
      return;
    }
    setState(() {
      _phase = _UpdatePhase.done;
      _needConsent = false;
      _status = switch (outcome) {
        ReleaseInstallOutcome.installerOpened => _reusedCached
            ? '已有安装包，已打开安装器，请按提示完成安装'
            : '已打开安装器，请按提示完成安装',
        ReleaseInstallOutcome.unsupported => '当前平台不支持应用内安装，请用浏览器下载',
        _ => '更新失败，请稍后重试或复制地址手动下载',
      };
    });
  }

  Future<void> _openLink(String url) async {
    final ok = await openInSystemBrowser(Uri.parse(url));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开浏览器，请手动复制下载地址')),
      );
    }
  }

  Future<void> _close() async {
    if (_silence && widget.result.hasUpdate) {
      await widget.onSkip(widget.result.release!.version);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.result.release!.pageUrl));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制官方下载地址')),
      );
    }
  }

  /// The idle action row: download / copy / close. Desktop keeps them in one
  /// plain row with 关闭 on the right; a phone uses real buttons in the first
  /// row and leaves 关闭 as a default TextButton in the second row's corner.
  /// [inApp] decides whether 下载更新 runs the in-app flow or opens the browser.
  List<Widget> _idleActions(
    AppRelease release,
    bool newer,
    ReleaseAsset? asset,
    bool compact,
  ) {
    final browserUrl = asset?.url ?? release.pageUrl;
    final canDownload = newer && (asset != null || release.assets.isNotEmpty);
    final downloadLabel = asset != null ? '下载更新' : '查看下载';
    Future<void> download() async {
      final chosen = asset;
      if (chosen != null && _canInstallInApp) {
        await _startInstall(chosen);
      } else {
        await _openLink(GitHubMirrors.accelerated(browserUrl));
      }
    }

    if (!compact) {
      return [
        Row(
          children: [
            if (canDownload)
              TextButton(
                onPressed: () => unawaited(download()),
                child: Text(downloadLabel),
              ),
            if (newer)
              TextButton(
                onPressed: _copy,
                child: const Text('复制官方下载地址'),
              ),
            const Spacer(),
            TextButton(onPressed: _close, child: const Text('关闭')),
          ],
        ),
      ];
    }

    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (canDownload) ...[
                Expanded(
                  child: FilledButton(
                    onPressed: () => unawaited(download()),
                    style: _rowButtonStyle,
                    child: Text(downloadLabel),
                  ),
                ),
                if (newer) const SizedBox(width: 12),
              ],
              if (newer)
                Expanded(
                  child: OutlinedButton(
                    onPressed: _copy,
                    style: _rowButtonStyle,
                    child: const Text('复制官方下载地址'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: _close, child: const Text('关闭')),
            ],
          ),
        ],
      ),
    ];
  }

  /// Progress row shown instead of the idle actions while downloading. The
  /// cancel button flips a flag the downloader polls between chunks; the
  /// dialog stays open so the user can retry or copy the link.
  List<Widget> _downloadingActions(bool compact) {
    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text('正在下载更新…', style: TextStyle(fontSize: LcbType.caption)),
            const Spacer(),
            Text(
              '${(_progress * 100).round()}%',
              style: const TextStyle(fontSize: LcbType.caption),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: _progress),
      ],
    );
    final cancel = TextButton(
      onPressed: () => setState(() => _cancelled = true),
      child: const Text('取消'),
    );
    if (!compact) {
      return [
        Row(
          children: [
            Expanded(child: progress),
            const SizedBox(width: 12),
            cancel,
          ],
        ),
      ];
    }
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          progress,
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: cancel),
        ],
      ),
    ];
  }

  List<Widget> _phaseActions(
    AppRelease release,
    bool newer,
    ReleaseAsset? asset,
    bool compact,
  ) {
    switch (_phase) {
      case _UpdatePhase.downloading:
        return _downloadingActions(compact);
      case _UpdatePhase.done:
        return _doneActions(newer, compact);
      case _UpdatePhase.idle:
        return _idleActions(release, newer, asset, compact);
    }
  }

  /// Terminal status row: a message plus 关闭. On failure the copy action
  /// stays available so the user always has a manual fallback. On a phone the
  /// long status must own its own line — squeezing it into a Row beside two
  /// TextButtons wrapped it into three lines and collided with the buttons.
  ///
  /// When the system installer needs the one-time consent, the dialog has
  /// already opened the settings page; coming back offers 继续安装 as the
  /// primary action so the user doesn't have to reopen the dialog.
  List<Widget> _doneActions(bool newer, bool compact) {
    final status = Text(_status ?? '', style: const TextStyle(fontSize: LcbType.caption));
    final awaitingConsent = _needConsent && _lastAsset != null;

    if (awaitingConsent) {
      if (!compact) {
        return [
          Row(
            children: [
              Expanded(child: status),
              if (newer)
                TextButton(
                  onPressed: _copy,
                  child: const Text('复制官方下载地址'),
                ),
              TextButton(
                onPressed: () => unawaited(_retryInstall()),
                child: const Text('继续安装'),
              ),
              TextButton(onPressed: _close, child: const Text('关闭')),
            ],
          ),
        ];
      }
      return [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            status,
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => unawaited(_retryInstall()),
                    style: _rowButtonStyle,
                    child: const Text('继续安装'),
                  ),
                ),
                if (newer) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _copy,
                      style: _rowButtonStyle,
                      child: const Text('复制官方下载地址'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: _close, child: const Text('关闭')),
              ],
            ),
          ],
        ),
      ];
    }

    if (!compact) {
      return [
        Row(
          children: [
            Expanded(child: status),
            if (newer)
              TextButton(
                onPressed: _copy,
                child: const Text('复制官方下载地址'),
              ),
            TextButton(onPressed: _close, child: const Text('关闭')),
          ],
        ),
      ];
    }
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          status,
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (newer)
                TextButton(
                  onPressed: _copy,
                  child: const Text('复制官方下载地址'),
                ),
              TextButton(onPressed: _close, child: const Text('关闭')),
            ],
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.result.release!;
    final newer = widget.result.hasUpdate;
    final title = newer ? '发现新版本 ${release.version}' : '已是最新版本';
    // CI publishes APKs before the Windows zip; assets.first would hand a
    // desktop user an APK. Match by platform instead, by asset file name, and
    // keep the digest so the in-app download can verify the bytes.
    final platform = detectLcbPlatform();
    final asset = pickReleaseAssetDetail(
      release.assetDetails,
      isAndroid: platform == LcbPlatform.android,
      isWindows: platform == LcbPlatform.windows,
    );
    // Match the browse panel's dialog width: 12px gutters and the full
    // remaining width on a phone, a fixed 591px card on desktop.
    final compact = updateDialogIsCompact(MediaQuery.sizeOf(context).width);
    return LcbDialogShell(
      title: title,
      width: compact ? double.maxFinite : 591,
      expand: compact,
      // The shell default (38px) matches the original desktop card's full-width
      // bottom button. On a phone this dialog ends with a small 关闭 TextButton
      // instead, so 38px reads as a large empty band under it. Other compact
      // sheets already use 12-20px; match the tighter end here.
      bottomPadding: compact ? 2 : 12,
      // The release notes can be very long. Without Flexible the shell's
      // Column hands the scroll view unbounded height and it overflows the
      // dialog (yellow/black stripes); Flexible gives it the remaining space.
      flexibleChild: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: LcbDialogShell.titleGap),
          // Cap the phone dialog's height; the long release notes scroll inside
          // instead of pushing the title and buttons off a short screen. Desktop
          // keeps the content-sized card, bounded by the shell's max height.
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: compact ? 320 : double.infinity,
              ),
              child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The interpolated version string cannot be const.
                  // ignore: prefer_const_constructors
                  Text(
                    '当前 ${LcbAppInfo.version}（${LcbAppInfo.build}）',
                    style: TextStyle(
                      fontSize: LcbType.caption,
                      color: LcbColors.settingsVersion,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (release.notes.isNotEmpty)
                    releaseNotesView(release.notes),
                  if (newer) ...[
                    const SizedBox(height: 8),
                    Text(
                      downloadHintFor(platform),
                      style: TextStyle(
                          fontSize: LcbType.caption, color: LcbColors.settingsQuiet),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Icon(Icons.notifications_off_outlined, size: 16),
                        const SizedBox(width: 6),
                        const Text('不再提示这个版本',
                            style: TextStyle(fontSize: LcbType.caption)),
                        const Spacer(),
                        Checkbox(
                          value: _silence,
                          onChanged: (value) {
                            setState(() => _silence = value ?? false);
                          },
                        ),
                      ],
                    ),
                  ],
                ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ..._phaseActions(release, newer, asset, compact),
        ],
      ),
    );
  }
}
