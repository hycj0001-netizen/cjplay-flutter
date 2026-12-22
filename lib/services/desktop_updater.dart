import 'dart:io' as io;

import 'dart:io' show Process, ProcessStartMode;

import 'package:path/path.dart' as p;

/// Windows updater script.
///
/// Parameters arrive on the command line rather than being interpolated into
/// the body, so paths containing spaces or quotes never need escaping here.
/// Sequence: wait for the main PID to exit, stop any helper processes still
/// running from the app directory (node.exe / python.exe hold file locks),
/// wait for the executable handle to free, expand the verified zip over the
/// install directory, then relaunch the new build.
///
/// A small always-on-top notice covers the gap between the old app exiting and
/// the new window appearing. The work runs on a background runspace so the
/// notice's message loop keeps repainting; the notice is best-effort and can
/// never block the update itself.
const windowsUpdaterScript = r'''
param(
  [string]$AppDir,
  [string]$ZipPath,
  [string]$ExeName,
  [int]$ParentPid
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$LogPath = Join-Path ([System.IO.Path]::GetTempPath()) 'lcb_updater.log'
function Write-UpdaterLog([string]$Message) {
  try {
    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
  } catch { }
}
Write-UpdaterLog "start appDir=$AppDir zip=$ZipPath exe=$ExeName parent=$ParentPid"

# A small always-on-top notice covers the gap between the old app exiting and
# the new one starting. WinForms ships with Windows, so there is no new
# dependency. The update work runs on a background runspace; this thread stays
# free to pump the notice's message loop so it never shows as "not responding".
# Every notice call is wrapped in try/catch: a UI failure must never stop the
# update itself.
$notice = $null
try {
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing
  $notice = New-Object System.Windows.Forms.Form
  $notice.Text = '正在更新'
  $notice.FormBorderStyle = 'None'
  $notice.StartPosition = 'CenterScreen'
  $notice.TopMost = $true
  $notice.ShowInTaskbar = $false
  $notice.Width = 360
  $notice.Height = 120
  $notice.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
  $label = New-Object System.Windows.Forms.Label
  $label.Text = "正在完成更新，请稍候`r`n新版本将自动启动"
  $label.Dock = 'Fill'
  $label.TextAlign = 'MiddleCenter'
  $label.Font = New-Object System.Drawing.Font('Microsoft YaHei', 11)
  $notice.Controls.Add($label)
  $notice.Show()
  [System.Windows.Forms.Application]::DoEvents()
  Write-UpdaterLog 'notice shown'
} catch {
  Write-UpdaterLog "notice failed: $($_.Exception.Message)"
  $notice = $null
}

$work = {
  param(
    [string]$Dir,
    [string]$Zip,
    [string]$Exe,
    [int]$ParentPid,
    [string]$LogPath
  )
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  function Write-UpdaterLog([string]$Message) {
    try {
      $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
      Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    } catch { }
  }

  # 1. The main process must be gone before its exe/dll can be overwritten.
  $deadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $deadline) {
    $proc = Get-Process -Id $ParentPid -ErrorAction SilentlyContinue
    if (-not $proc) { break }
    Start-Sleep -Milliseconds 200
  }
  Write-UpdaterLog 'parent exit wait done'

  # 2. Helper runtimes (node/python) may outlive the main process and lock
  #    files inside the app directory.
  Get-Process -ErrorAction SilentlyContinue |
    Where-Object {
      $_.Path -and $_.Path.StartsWith($Dir, [System.StringComparison]::OrdinalIgnoreCase)
    } |
    Stop-Process -Force -ErrorAction SilentlyContinue

  # 2.5 TVBox 兼容环境的模拟器与 adb 跑在 AppData 的插件目录里，不在 $Dir
  #     下，上面的清理碰不到。旧模拟器若带着异常 guest 活到新版启动之后，
  #     新版会复用同一台实例，然后一直报「播放代理 9978 未就绪」。更新前
  #     先让 emulator-5568 退出、再收掉插件目录下的进程（只限本插件路径，
  #     不碰用户其他安卓工具），新版启动时就是干净的冷启动。
  $TvBoxRoot = Join-Path $env:APPDATA 'LaiCuiBa\LaiCuiBa\environment_plugins\tvbox-android\engine'
  try {
    $TvBoxAdb = Join-Path $TvBoxRoot 'sdk\platform-tools\adb.exe'
    if (Test-Path -LiteralPath $TvBoxAdb) {
      & $TvBoxAdb -s emulator-5568 emu kill *> $null
      Write-UpdaterLog 'tvbox emulator kill issued'
    }
  } catch {
    Write-UpdaterLog "tvbox emulator cleanup failed: $($_.Exception.Message)"
  }
  try {
    Get-Process -ErrorAction SilentlyContinue |
      Where-Object {
        $_.Path -and $_.Path.StartsWith($TvBoxRoot, [System.StringComparison]::OrdinalIgnoreCase)
      } |
      Stop-Process -Force -ErrorAction SilentlyContinue
    Write-UpdaterLog 'tvbox engine processes stopped'
  } catch {
    Write-UpdaterLog "tvbox process cleanup failed: $($_.Exception.Message)"
  }

  # 3. Wait for the exe handle to be released (media_kit's libmpv.dll too).
  $exePath = Join-Path $Dir $Exe
  $unlockDeadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $unlockDeadline) {
    try {
      $handle = [System.IO.File]::Open(
        $exePath,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::ReadWrite,
        [System.IO.FileShare]::None
      )
      $handle.Dispose()
      break
    } catch {
      Start-Sleep -Milliseconds 300
    }
  }

  # 4. The zip was already SHA-256 verified in-app; expand it over the install.
  Write-UpdaterLog 'expanding archive'
  Expand-Archive -LiteralPath $Zip -DestinationPath $Dir -Force
  Write-UpdaterLog 'archive expanded'

  # 5. Remove the downloaded package and start the new build.
  Remove-Item -LiteralPath $Zip -Force -ErrorAction SilentlyContinue
  Write-UpdaterLog "relaunching $exePath"
  Start-Process -FilePath $exePath -WorkingDirectory $Dir
  Write-UpdaterLog 'relaunch issued'
}

$runspace = [runspacefactory]::CreateRunspace()
$runspace.Open()
$ps = [powershell]::Create()
$ps.Runspace = $runspace
[void]$ps.AddScript($work).AddArgument($AppDir).AddArgument($ZipPath).AddArgument($ExeName).AddArgument($ParentPid).AddArgument($LogPath)
$async = $ps.BeginInvoke()
try {
  while (-not $async.IsCompleted) {
    if ($notice) {
      try { [System.Windows.Forms.Application]::DoEvents() } catch { }
    }
    Start-Sleep -Milliseconds 100
  }
  $ps.EndInvoke($async)
} catch {
  Write-UpdaterLog "update failed: $($_.Exception.Message)"
} finally {
  try { if ($notice) { $notice.Close(); $notice.Dispose() } } catch { }
  $ps.Dispose()
  $runspace.Close()
  $runspace.Dispose()
}
''';

typedef UpdaterProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  ProcessStartMode mode,
});

/// Writes the updater script and launches it, then hands control back to the
/// caller so the main app can close its window and exit.
///
/// The child is started with [ProcessStartMode.normal], not `detached`.
/// Measured on Windows 2026-12-07: a `detached` PowerShell child never runs a
/// single line once the parent calls `exit(0)` — the zip stays on disk and no
/// process is relaunched. `normal` inherits the parent's stdio handles, which
/// stay valid after the parent exits, so the script runs to completion.
///
/// All side effects are injectable: [processStarter] lets tests record the
/// exact command without spawning PowerShell, and [onRestart] is where the
/// production caller does `windowManager.close(); exit(0)`.
class DesktopUpdater {
  DesktopUpdater({
    required this.appDir,
    required this.zipPath,
    this.exeName = 'LaiCuiBa.exe',
    int? parentPid,
    UpdaterProcessStarter? processStarter,
    String? scriptDir,
  })  : pid = parentPid ?? io.pid,
        _processStarter = processStarter ?? _defaultProcessStarter,
        _scriptDir = scriptDir ?? io.Directory.systemTemp.path;

  final String appDir;
  final String zipPath;
  final String exeName;
  final int pid;

  final UpdaterProcessStarter _processStarter;
  final String _scriptDir;

  static Future<Process> _defaultProcessStarter(
    String executable,
    List<String> arguments, {
    ProcessStartMode mode = ProcessStartMode.normal,
  }) =>
      Process.start(executable, arguments, mode: mode);

  /// Arguments passed to the updater script. Exposed so tests can assert the
  /// paths, exe name and PID without launching a process. `-STA` is required
  /// by WinForms: the notice form lives on the main thread's STA apartment.
  List<String> get scriptArguments => [
    '-NoProfile',
    '-STA',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    p.join(_scriptDir, updaterScriptName),
    appDir,
    zipPath,
    exeName,
    '$pid',
  ];

  static const updaterScriptName = 'lcb_updater.ps1';

  /// Launches the updater and returns false when PowerShell cannot be started,
  /// so the caller can fall back to the browser instead of exiting with no
  /// update pending.
  Future<bool> applyAndRestart({
    required Future<void> Function() onRestart,
  }) async {
    final script = io.File(p.join(_scriptDir, updaterScriptName));
    try {
      // PowerShell 5.1 decodes a BOM-less .ps1 as the system ANSI codepage
      // (GBK on a Chinese Windows), turning the Chinese notice text into
      // mojibake. The BOM makes it read the file as UTF-8 instead.
      await script.writeAsString('\uFEFF$windowsUpdaterScript', flush: true);
      // Do NOT await exitCode: the script waits for THIS process to exit, so
      // awaiting it here would deadlock. The child inherits our stdio handles
      // and keeps running after we exit; the script suppresses its own stdout
      // so an unread pipe can never block it.
      await _processStarter(
        'powershell.exe',
        scriptArguments,
        mode: ProcessStartMode.normal,
      );
    } catch (_) {
      return false;
    }
    await onRestart();
    return true;
  }
}
