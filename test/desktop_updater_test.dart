import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lai_cui_ba/services/desktop_updater.dart';

void main() {
  group('windowsUpdaterScript', () {
    test('waits for the parent, frees locks, expands the zip, then relaunches',
        () {
      // The order matters: expanding while the app still holds the exe/dll
      // fails on Windows, and relaunching before extraction serves the old
      // build under the new version number.
      final parentWait = windowsUpdaterScript.indexOf('Get-Process -Id \$ParentPid');
      final stopHelpers = windowsUpdaterScript.indexOf('Stop-Process');
      final unlock = windowsUpdaterScript.indexOf('[System.IO.File]::Open');
      final expand = windowsUpdaterScript.indexOf('Expand-Archive');
      final relaunch = windowsUpdaterScript.indexOf('Start-Process');

      expect(parentWait, greaterThanOrEqualTo(0));
      expect(stopHelpers, greaterThan(parentWait));
      expect(unlock, greaterThan(stopHelpers));
      expect(expand, greaterThan(unlock));
      expect(relaunch, greaterThan(expand));
    });

    test('stops our TVBox emulator and plugin processes before expanding', () {
      // 在线升级前旧模拟器跑在 AppData 的插件目录里，不在安装目录下，
      // 不清理就会被新版复用成异常实例，卡在「播放代理 9978 未就绪」。
      // 清理必须发生在旧进程退出之后、解压替换文件之前。
      final parentWait =
          windowsUpdaterScript.indexOf('Get-Process -Id \$ParentPid');
      final tvboxKill = windowsUpdaterScript.indexOf('emu kill');
      final stopEngine =
          windowsUpdaterScript.indexOf("'tvbox engine processes stopped'");
      final expand = windowsUpdaterScript.indexOf('Expand-Archive');

      expect(tvboxKill, greaterThan(parentWait));
      expect(stopEngine, greaterThan(tvboxKill));
      expect(tvboxKill, lessThan(expand));
      expect(windowsUpdaterScript, contains('tvbox-android'));
      expect(windowsUpdaterScript, contains('emulator-5568'));
      // 只清理本插件目录下的进程，不能把用户其他安卓工具一并杀掉。
      expect(windowsUpdaterScript, contains('\$TvBoxRoot'));
      expect(windowsUpdaterScript, contains('StartsWith(\$TvBoxRoot'));
    });

    test('takes paths as parameters instead of interpolating them', () {
      expect(windowsUpdaterScript, contains('param('));
      expect(windowsUpdaterScript, contains('\$AppDir'));
      expect(windowsUpdaterScript, contains('\$ZipPath'));
      expect(windowsUpdaterScript, contains('\$ExeName'));
      expect(windowsUpdaterScript, contains('\$ParentPid'));
      // No hard-coded drive letter: installs may live on any volume.
      expect(windowsUpdaterScript, isNot(contains('C:\\\\')));
    });

    test('shows a top-most notice during the exit-to-relaunch gap', () {
      // The app is gone between exit(0) and the new window appearing, so a
      // PowerShell-owned form is the only thing that can tell the user the
      // update is still running. It must appear before the slow expansion and
      // close only after the new exe has been launched.
      expect(windowsUpdaterScript, contains('System.Windows.Forms.Form'));
      expect(windowsUpdaterScript, contains('TopMost'));
      expect(windowsUpdaterScript, contains('正在更新'));
      expect(
        windowsUpdaterScript.indexOf('\$notice.Show()'),
        lessThan(windowsUpdaterScript.indexOf('Expand-Archive')),
      );
      expect(
        windowsUpdaterScript.indexOf('\$notice.Close()'),
        greaterThan(windowsUpdaterScript.indexOf('Start-Process')),
      );
    });

    test('notice failure is isolated and work runs off the UI thread', () {
      // A WinForms failure must never block the update: the form setup is
      // wrapped in try/catch and the real work is dispatched to a runspace so
      // the main thread can keep pumping the message loop.
      expect(windowsUpdaterScript, contains('CreateRunspace'));
      expect(windowsUpdaterScript, contains('BeginInvoke()'));
      expect(windowsUpdaterScript, contains('Application]::DoEvents()'));
      final noticeTry = windowsUpdaterScript.indexOf('try {');
      final noticeCatch = windowsUpdaterScript.indexOf('notice failed:');
      final noticeShow = windowsUpdaterScript.indexOf('\$notice.Show()');
      expect(noticeTry, greaterThanOrEqualTo(0));
      expect(noticeCatch, greaterThan(noticeShow),
          reason: '弹窗失败必须被 catch 兜住，不能中断更新');
    });

    test('logs each step to a file for post-update diagnosis', () {
      // The updater runs after the app exits, with no console or UI to report
      // a failure. A disk log is the only way to see where a run stopped.
      expect(windowsUpdaterScript, contains('lcb_updater.log'));
      expect(windowsUpdaterScript, contains('Write-UpdaterLog'));
      expect(
        windowsUpdaterScript.indexOf("Write-UpdaterLog 'expanding archive'"),
        lessThan(
          windowsUpdaterScript.indexOf('Expand-Archive'),
        ),
      );
      expect(
        windowsUpdaterScript.indexOf("Write-UpdaterLog 'relaunch issued'"),
        greaterThan(
          windowsUpdaterScript.indexOf('Start-Process'),
        ),
      );
    });
  });

  group('DesktopUpdater', () {
    late Directory tempDir;
    String? launchedExecutable;
    ProcessStartMode? launchedMode;
    var restartCalls = 0;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lcb_updater_test_');
      launchedExecutable = null;
      launchedMode = null;
      restartCalls = 0;
    });

    tearDown(() async {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('script arguments carry app dir, zip, exe name and pid', () {
      final args = DesktopUpdater(
        appDir: r'C:\Program Files\LaiCuiBa',
        zipPath: r'C:\Temp\lcb\release.zip',
        parentPid: 4242,
        scriptDir: tempDir.path,
      ).scriptArguments;

      expect(args.first, '-NoProfile');
      // WinForms requires a single-threaded apartment on the main thread.
      expect(args, contains('-STA'));
      expect(args, contains('-ExecutionPolicy'));
      expect(args, contains('Bypass'));
      expect(args, contains('-File'));
      expect(args, contains(r'C:\Program Files\LaiCuiBa'));
      expect(args, contains(r'C:\Temp\lcb\release.zip'));
      expect(args, contains('LaiCuiBa.exe'));
      expect(args, contains('4242'));
    });

    test('writes the script, launches attached, then restarts', () async {
      // Use a starter that records and returns a never-completing process
      // stub via a real process we can immediately kill on Linux/macOS, or
      // simply assert launch side effects by catching the expected stub error
      // path. Here we record through a separate successful starter.
      late List<String> recorded;
      final u = DesktopUpdater(
        appDir: '/apps/lcb',
        zipPath: '/tmp/release.zip',
        parentPid: 7,
        scriptDir: tempDir.path,
        processStarter: (
          executable,
          arguments, {
          mode = ProcessStartMode.normal,
        }) async {
          recorded = arguments;
          launchedExecutable = executable;
          launchedMode = mode;
          return Process.start('echo', ['ok']);
        },
      );

      final ok = await u.applyAndRestart(
        onRestart: () async {
          restartCalls++;
        },
      );

      expect(ok, isTrue);
      expect(launchedExecutable, 'powershell.exe');
      // Regression: a detached child never runs once the parent calls exit(0)
      // on Windows (measured 2026-12-07). It must inherit stdio handles.
      expect(launchedMode, ProcessStartMode.normal);
      expect(recorded, contains('/apps/lcb'));
      expect(recorded, contains('/tmp/release.zip'));
      expect(restartCalls, 1);
      final script = File('${tempDir.path}/lcb_updater.ps1');
      expect(script.existsSync(), isTrue);
      // PowerShell 5.1 needs the UTF-8 BOM to decode the Chinese notice text
      // correctly; without it the form shows mojibake under a GBK codepage.
      final bytes = script.readAsBytesSync();
      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(
        utf8.decode(bytes.skip(3).toList()),
        windowsUpdaterScript,
        reason: 'BOM 之外的内容必须与脚本常量一致',
      );
    });

    test('a failed PowerShell start does not restart the app', () async {
      var starterCalled = false;
      final u = DesktopUpdater(
        appDir: '/apps/lcb',
        zipPath: '/tmp/release.zip',
        parentPid: 7,
        scriptDir: tempDir.path,
        processStarter: (
          executable,
          arguments, {
          mode = ProcessStartMode.normal,
        }) async {
          starterCalled = true;
          throw StateError('no powershell');
        },
      );

      final ok = await u.applyAndRestart(
        onRestart: () async {
          restartCalls++;
        },
      );

      expect(ok, isFalse);
      expect(starterCalled, isTrue);
      expect(restartCalls, 0, reason: '启动失败时必须留给 UI 降级，不能退出');
    });
  });
}
