#!/usr/bin/env python3
"""打包 LaiCuiBa「TVBox 兼容环境」插件 ZIP。

从本机已验证可行的 Android SDK 组装一套最小可运行运行时，产出可供
LaiCuiBa 设置页「从文件安装环境插件」导入的 ZIP。

已验证可行的组合（2026-12-12）：
  - emulator 35.2.10 (本地 SDK E:/app/Android/android-sdk/emulator)
  - android-34/google_apis/x86_64 镜像
  - 启动参数 -gpu swiftshader_indirect（不用原版 -gpu host，那套 boot 不起来）
  - scrcpy mirror: .probe/tvbox-env/mirror/（投屏成「源配置窗口」）

ZIP 结构对齐原版 BieCuiLe：
  mirror/                 scrcpy + SDL3/ffmpeg DLL（与原版顶层同名）
  sdk/emulator/           emulator 35.2.10
  sdk/platform-tools/     adb
  sdk/platforms/.keep     emulator 校验 SDK root 所需
  sdk/system-images/...   android-34/google_apis/x86_64 完整镜像
  avd-template/           已验证可 boot 的 AVD 模板（替代原版闭源的现场生成）
  tvbox-runtime.json      清单，与原版同名同构

宿主 apk **不随本插件分发**：它由客户端安装包的 CMake install 放到
<安装目录>/data/tvbox-host.apk，跟着客户端一起升级。插件是「配一次就不动」
的养老包，混进 17MB apk 只会让换宿主变成重下 1.6GB 环境；而且老包里那份
是原版 com.langhuan.tv，装上去 am start 永远起不来。

只有 avd-template/ 是必要差异：原版靠闭源 tvbox_process.exe 现场生成 AVD，
本方案实测空壳 AVD 在本机 240s 都 boot 不完，故随包带一份已验证模板。
安装后模板只用于首次初始化，真正的 AVD 落在独立用户数据目录，插件升级
不会覆盖——对应原版文案「更新软件无需重新下载环境，源配置登录信息会保留」。

体积控制：
  - 主 system.img 4107MB 靠 ZIP DEFLATE 压缩（约 1.4GB）
  - AVD 模板排除 snapshots/（2.1GB，已禁用快照）与 *.qcow2（1.1GB，
    实测删掉后用 10MB userdata-qemu.img 作 base 仍 67s boot），仅约 96MB
  - --slim 贴齐原版裁剪力度：排除 lib64/qt 图形栈、非 x86_64 的 qemu、
    编译期头文件/cmake 脚本，emulator 从 ~400MB 降到 ~124MB（原版 ~145MB）；
    gfxstream/swiftshader/mesa/netsimd 等运行期 DLL 全部保留，实测可 boot。

用法：
  python tool/build_tvbox_plugin.py --out <输出.zip>
  python tool/build_tvbox_plugin.py --out <输出.zip> --slim
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

VERSION = "1.0.0"
# 清单文件名与原版 BieCuiLe 一致（对齐热升级/共存语义）。
MANIFEST_NAME = "tvbox-runtime.json"

DEFAULT_SDK = Path("E:/app/Android/android-sdk")
DEFAULT_MIRROR = Path(
    "E:/code/AndroidProjects/FengMi/.probe/tvbox-env/mirror"
)
# 已在本机验证过 19s boot 成功的种子 AVD；打包时完整复制，避免空壳 AVD 卡 boot。
DEFAULT_SEED_AVD = Path("C:/Users/lxy/.android/avd/LcbTV34.avd")

# emulator 裁剪规则（仅 --slim 生效），力度贴齐原版 BieCuiLe：
# 原版只带 200 文件 / 145MB，完全不含 lib64/qt 图形栈，qemu 只带
# x86_64 headless 一个。我们保留其余全部 DLL（gfxstream/swiftshader/mesa/
# netsimd 等），避免 boot 期缺依赖。
SLIM_SKIP_DIR_PREFIXES = (
    ("lib64", "qt"),   # Qt WebEngine GUI 皮肤栈，-no-window 用不到
    ("include",),      # C++ 头文件
    ("lib", "cmake"),  # 编译期构建脚本
)
# qemu 下只保留这个；其余架构（aarch64/armel/i386）与非 headless 变体全排除。
SLIM_QEMU_KEEP = "qemu-system-x86_64-headless.exe"
SLIM_SKIP_FILES = {
    "qsn.exe",                # 图形皮肤查询工具
    "glslangValidator.exe",   # 编译期 shader 工具
    "android-emu-agents.lib",
    "libprotobuf.lib",
}

# AVD 里不需要随插件分发的运行期生成文件（首启自动重建）。
# 单独验证过：保留种子 config + 10MB userdata-qemu.img、删除 1.1GB qcow2 后
# 仍能 boot（67s），因此 qcow2 也排除，插件体积减少约 1GB。
AVD_SKIP_SUFFIXES = (
    ".qcow2",
    ".lock",
    "multiinstance.lock",
    "emu-launch-params.txt",
    "bootcompleted.ini",
    "read-snapshot.txt",
    "snapshot.trace",
    "version_num.cache",
    "AVD.conf",
    "quickbootChoice.ini",
    "hardware-qemu.ini",
    "emulator-user.ini",
)
# snapshots/ 里 ram.img 单文件 2.1GB；启动参数显式禁用了快照加载/保存。
AVD_SKIP_DIRS = {"snapshots", "tmpAdbCmds"}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def copy_tree(src: Path, dst: Path, slim: bool = False) -> int:
    """复制目录，返回文件数。slim 时排除已知无关项。"""
    count = 0
    dst.mkdir(parents=True, exist_ok=True)
    for item in src.rglob("*"):
        if not item.is_file():
            continue
        rel = item.relative_to(src)
        if slim:
            parts = rel.parts
            if any(parts[:len(pre)] == pre for pre in SLIM_SKIP_DIR_PREFIXES):
                continue
            # qemu/ 下只保留 x86_64 headless 一个可执行体。
            if len(parts) > 1 and parts[0] == "qemu" and item.name != SLIM_QEMU_KEEP:
                continue
            if item.name in SLIM_SKIP_FILES:
                continue
        target = dst / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(item, target)
        count += 1
    return count


def build_avd(staging: Path, sdk: Path, seed_avd: Path) -> None:
    """把已 boot 成功的种子 AVD 复制进插件的 avd-template/。

    image.sysdir.1 用相对路径，emulator 相对 ANDROID_HOME(=sdk/) 解析；
    服务层 start() 设置 ANDROID_HOME=<engineRoot>/sdk、
    ANDROID_AVD_HOME=<dataRoot>/avd，任意安装路径都能工作。
    模板里的 ini 只放占位，安装时由 Dart 写绝对路径到数据目录。

    种子存在时完整复制（排除 snapshots/ 与运行期锁），否则退回空壳 AVD。
    """
    avd = staging / "avd-template"
    # 模板名（TVBox_Host）与应用启动的实例名（LaiCuiBa_TVBox）各自独立：
    # 这里只产出模板，Dart 安装时从模板复制到用户数据目录并换成实例名。
    avd_dir = avd / "TVBox_Host.avd"
    avd_dir.mkdir(parents=True, exist_ok=True)

    if seed_avd.is_dir():
        count = 0
        for item in seed_avd.rglob("*"):
            if not item.is_file():
                continue
            rel = item.relative_to(seed_avd)
            # snapshots/ 与 tmpAdbCmds/ 是运行期垃圾；ram.img 单文件就有 2.1GB。
            if any(part in AVD_SKIP_DIRS for part in rel.parts[:-1]):
                continue
            # `hardware-qemu.ini.lock/` 是**目录**，里面的 pid 文件名本身不带
            # .lock：只按文件后缀过滤会漏掉它（确实漏过，靠安装前清锁兜住）。
            if any(part.endswith(".lock") for part in rel.parts):
                continue
            # 这些是"后缀"而非完整文件名：userdata-qemu.img.qcow2 必须被
            # ".qcow2" 命中，否则 1.1GB 增量层会被误打进插件。
            if item.name.endswith(AVD_SKIP_SUFFIXES):
                continue
            target = avd_dir / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(item, target)
            count += 1
        print(f"  从种子 AVD 复制 {count} 个文件")
    else:
        print(f"  警告：种子 AVD 不存在（{seed_avd}），退回空壳 AVD；boot 可能失败")
        # 空壳 userdata：emulator 首启 resize 成实际分区（本组合实测不可靠）。
        userdata_src = sdk / "system-images" / "android-34" / "google_apis" / "x86_64" / "userdata.img"
        if userdata_src.exists():
            shutil.copy2(userdata_src, avd_dir / "userdata.img")

        config = """PlayStore.enabled=no
abi.type=x86_64
avd.ini.encoding=UTF-8
disk.dataPartition.path=<temp>
disk.dataPartition.size=10G
disk.cachePartition.size=66MB
fastboot.forceColdBoot=yes
hw.audioInput=no
hw.audioOutput=no
hw.camera.back=none
hw.camera.front=none
hw.cpu.arch=x86_64
hw.cpu.ncore=4
hw.gpu.enabled=no
hw.gpu.mode=auto
hw.keyboard=yes
hw.lcd.density=160
hw.lcd.height=540
hw.lcd.width=960
hw.mainKeys=no
hw.ramSize=2048
hw.useext4=yes
image.sysdir.1=system-images\\android-34\\google_apis\\x86_64\\
sdcard.size=512 MB
showDeviceFrame=no
tag.display=Google APIs
tag.id=google_apis
target=android-34
"""
        (avd_dir / "config.ini").write_text(config, encoding="utf-8")

    # path 由 LaiCuiBa 安装时按实际路径动态写入（见 tvbox_host._write_avd_ini），
    # 插件内只放占位，避免写死开发机绝对路径。
    ini = (
        "avd.ini.encoding=UTF-8\n"
        "path=\n"
        "target=android-34\n"
    )
    # 模板 ini 存在与否不影响：Dart 安装时会在数据目录另写实例名 .ini。
    (avd / "TVBox_Host.ini").write_text(ini, encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, help="输出 ZIP 路径")
    ap.add_argument("--sdk", type=Path, default=DEFAULT_SDK)
    ap.add_argument("--mirror", type=Path, default=DEFAULT_MIRROR)
    ap.add_argument("--seed-avd", type=Path, default=DEFAULT_SEED_AVD)
    ap.add_argument("--slim", action="store_true", help="裁剪 emulator 无关文件")
    args = ap.parse_args()

    sdk: Path = args.sdk
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    required = [
        sdk / "emulator" / "emulator.exe",
        sdk / "platform-tools" / "adb.exe",
        sdk / "system-images" / "android-34" / "google_apis" / "x86_64" / "system.img",
        args.mirror / "scrcpy.exe",
    ]
    missing = [str(p) for p in required if not p.exists()]
    if missing:
        print("缺少必需文件：", *missing, sep="\n  ")
        return 1

    with tempfile.TemporaryDirectory(prefix="tvbox_plugin_") as td:
        staging = Path(td)

        sdk_dst = staging / "sdk"

        print("[1/5] 复制 emulator…")
        n = copy_tree(sdk / "emulator", sdk_dst / "emulator", args.slim)
        print(f"  {n} 个文件")

        print("[2/5] 复制 android-34 镜像（跳过空壳外的运行期大文件）…")
        img_src = sdk / "system-images" / "android-34" / "google_apis" / "x86_64"
        img_dst = sdk_dst / "system-images" / "android-34" / "google_apis" / "x86_64"
        img_dst.mkdir(parents=True, exist_ok=True)
        # 必须递归复制：data/misc/emulator/config/radioconfig.xml、gpu.config、
        # apns-conf.xml 等子目录文件是 guest 启动必需，漏掉会卡在 boot。
        count = 0
        for f in img_src.rglob("*"):
            if not f.is_file():
                continue
            if f.name.endswith(".qcow2"):
                continue
            rel = f.relative_to(img_src)
            target = img_dst / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(f, target)
            count += 1
        print(f"  {count} 个文件")

        print("[3/5] 复制 adb / scrcpy mirror…")
        pt_src = sdk / "platform-tools"
        pt_dst = sdk_dst / "platform-tools"
        pt_dst.mkdir(parents=True, exist_ok=True)
        for name in ("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll"):
            if (pt_src / name).exists():
                shutil.copy2(pt_src / name, pt_dst / name)
        # 宿主 apk 刻意不复制：它随客户端安装包放在 <安装目录>/data/ 下，
        # 由客户端自己 adb install（见 lib/services/tvbox_host.dart 的 apkPath）。
        copy_tree(args.mirror, staging / "mirror")
        print("  ok")

        print("[4/5] 写 AVD 与清单…")
        build_avd(staging, sdk, args.seed_avd)

        # emulator 校验 SDK root（sdk/）时必须存在 platforms/ 子目录，
        # 否则 "Broken AVD system path" PANIC（即使 system-images 齐全）。
        # ZIP 不保存空目录，放一个占位文件确保解压后目录存在，并纳入校验。
        platforms = sdk_dst / "platforms"
        platforms.mkdir(parents=True, exist_ok=True)
        (platforms / ".keep").write_text("", encoding="utf-8")

        files = []
        for f in sorted(staging.rglob("*")):
            if not f.is_file():
                continue
            rel = f.relative_to(staging).as_posix()
            if rel == MANIFEST_NAME:
                continue
            files.append({
                "path": rel,
                "bytes": f.stat().st_size,
                "sha256": sha256(f),
            })
        manifest = {"version": VERSION, "files": files}
        (staging / MANIFEST_NAME).write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        print(f"  {len(files)} 个受校验文件")

        print("[5/5] 打 ZIP（DEFLATE）…")
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            # 清单放最前，便于只读扫描快速读取。
            z.write(staging / MANIFEST_NAME, MANIFEST_NAME)
            for f in sorted(staging.rglob("*")):
                if not f.is_file() or f.name == MANIFEST_NAME:
                    continue
                z.write(f, f.relative_to(staging).as_posix())

    size_mb = out.stat().st_size / 1048576
    print(f"完成：{out}（{size_mb:.1f} MB，version={VERSION}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
