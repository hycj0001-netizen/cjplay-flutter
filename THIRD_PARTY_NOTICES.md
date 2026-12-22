# 第三方组件与许可证声明

本项目本体（`lib/`、`windows/`、`tool/` 与各平台 runner）以 **MIT** 授权，
见根目录 [LICENSE](LICENSE)。以下组件各自保留原有许可证，不因本项目授权而
改变。

## 随包分发的 TVBox 兼容宿主 APK

`assets/tvbox-host.apk` — 17,993,590 字节，SHA-256
`956ea4795f5000eae2e9db5b9af6b6c9eb8647386130e6033235a7c7566fff55`。

**用途**：桌面端没有 `DexClassLoader`，以 `csp_` 开头的 TVBox 源（spider 打成
jar）在客户端里无处执行。这个 apk 就是那个 Android guest：客户端在模拟器里
装它，用 `am start` 把 64 位 token 递进去，再经 `127.0.0.1:10079/rpc` 调它的
spider。构建时由 `windows/CMakeLists.txt` 放到 `<安装目录>/data/tvbox-host.apk`
（原版「别催了」1.1.9 也是这个位置），刻意不进 Flutter assets——那会把这
17.2 MB 一并塞进 Android 包，而 Android 端走内置 spider，用不到它。

**来源与改造**：取自原版「别催了」（BieCuiLe）1.0.6 的宿主应用，包名由
`com.langhuan.tv` 改为 `app.laicuiba.tv`（必须与客户端 `hostPackageName` 一致，
否则 `am start` 起不来），随后重签。

**签名**：自签证书 `CN=John Zhu, O=Open Club`（subject 与 issuer 相同），仅用于
本项目的内部测试包，不是任何应用商店的分发签名。因此它无法覆盖安装任何商店
版本，也不应与商店版本共用数据目录。

**可复现性**：改包名与重签这一步目前是手工完成的，重签脚本没有入库。在补齐
之前，这个二进制无法从源码复现——升级宿主意味着重做一遍并同步更新上表的
SHA-256。`tool/verify_windows_bundle.dart` 会在构建期核对产物里那份与
`assets/` 里这份是否逐字节相同，但**不**核对来源。

**授权**：该 apk 由本项目维护者改造并自签，与原版分属不同包名；再分发范围按
原版的授权约定处理，本项目未就此单独取得许可。

## TVBox 兼容环境插件包内的第三方件

「TVBox 兼容环境」插件 ZIP 不由本仓库构建（由 `tool/build_tvbox_plugin.py`
在本机从 Android SDK 组装，约 1.6 GB），但它随客户端一起分发，其中包含：

| 组件 | 位置 | 许可证 |
|---|---|---|
| Android Emulator、platform-tools（adb）、android-34 `google_apis/x86_64` 系统镜像 | `sdk/` | 受 Android SDK 许可约束（Google），本项目按原样随插件包流转 |
| scrcpy（投屏前端与 server） | `mirror/scrcpy.exe`、`mirror/scrcpy-server` | Apache-2.0，全文见包内 `mirror/LICENSE.txt` |
| SDL3 | `mirror/SDL3.dll` | zlib |
| FFmpeg 运行库（avcodec-63 / avformat-63 / avutil-61 / swresample-7） | `mirror/*.dll` | LGPL-2.1-or-later（取决于构建配置） |
| libusb | `mirror/libusb-1.0.dll` | LGPL-2.1 |
| AVD 模板 | `avd-template/` | 本项目从已验证可启动的 AVD 导出，同本项目 |

宿主 apk **不在**插件包里：它跟着客户端安装包走，见上一节。插件包内若出现
`tvbox-host.apk` 残留副本，那是原版 `com.langhuan.tv`，与本客户端包名不符、
起不来，安装流程不会使用它。

## 其他第三方组件

- `libmpv`（经 media_kit 分发）— LGPL
- 标题字体 — SIL Open Font License，见 `assets/fonts/OFL-LICENSE.txt`
- Python 3.11 — Android 端由 Chaquopy 编译进 APK，许可遵循上游（PSF License）
- Node.js 运行时 — 由用户在设备端自行安装，见下方分发策略；许可遵循上游
- Flutter SDK 与 Dart 运行时 — BSD-style，见 Flutter 官方声明

## Node 运行时的分发策略

猫源（catvod `.js` / `node:` 单文件源）依赖 Node 18 运行时。上游 FongMi/TV 的
做法是**随 APK 内置**：`nodejs` 模块既含 `libnodebridge.so`（`node_bridge.cpp`
提供 `startNodeWithArguments()` JNI 入口），也含 `libnode.so` 本体
（`arm64-v8a` 约 47 MB、`armeabi-v7a` 约 41 MB），由 `NodeService` 解出后
`System.load`，独立进程运行，经 NanoHTTPD 的 `/msg` 与主线程通信。

LaiCuiBa **不内置** `libnode.so`：`android/app/src/main/jni/node_shim.c` 只是一个
`dlopen` 壳，用户从「猫源配置与网盘登录」入口安装 18.20.4 的 `libnode.so`（按
ABI 校验 SHA256）后由 shim 载入。每个 ABI 因此少 40–47 MB 包体，运行时的获取
留在用户侧。

由此产生的行为差异是预期内的，并非缺陷：

- 猫源在 x86 设备上不可用（`android/app/build.gradle.kts` 注明
  "x86_64 has no Node shim"）；FongMi/TV 本身也只发布 ARM 包。
- 桌面端的 Node 与 Python 由 `RuntimePaths` 在安装目录旁解析；缺失时设置页
  如实报缺，不做隐式下载。

## 上游项目与原版的关系

LaiCuiBa 是从零重写的客户端，与「别催了」（BieCuiLe）1.0.6 原版不共享源码。
上游参考实现是独立的开源项目 [FongMi/TV](https://github.com/FongMi/TV)，不是从
原版反编译所得。本分支（master）不含任何 GPLv3 源码；Android 端的 GPLv3 组件
（`catvod`、QuickJS）只在 `develop` 分支及其发行包中出现，其声明见该分支的
同名文件。
