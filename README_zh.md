# 来催吧（LaiCuiBa）

[English](README.md) | 简体中文

**一个能指向你自己的片源、而且真的能播的媒体客户端。**
这是从零用 Flutter 重写的「别催了」1.0.6（BieCuiLe，Windows），保留你熟悉的界面与导航，同时修复原版绕不开的播放失败问题。

[![CI](https://github.com/zhujinrun/LaiCuiBa/actions/workflows/ci.yml/badge.svg)](https://github.com/zhujinrun/LaiCuiBa/actions/workflows/ci.yml) ![Flutter](https://img.shields.io/badge/Flutter-3.44.9-02569B?logo=flutter) ![Platforms](https://img.shields.io/badge/platforms-Windows%20%7C%20Android-lightgrey) ![Tests](https://img.shields.io/badge/tests-2059%20passing-brightgreen) ![Version](https://img.shields.io/badge/version-0.5.7-blue) ![License](https://img.shields.io/badge/license-MIT-blue)

![LaiCuiBa 首页 —— 轮播、继续观看、直播分类](docs/screenshots/home.jpg)

> LaiCuiBa 是独立项目，与原版没有任何代码共享 —— 原版是 Flutter AOT snapshot，无法反编译。它自带 `media_kit_libs_video` 的 `libmpv` 与 OFL 授权的标题字体；Node / Python 运行时由本机对应版本组装而来。

---

## 下载

每个 tag 的预编译包都在 [GitHub Releases 页面](https://github.com/zhujinrun/LaiCuiBa/releases)：

文件名带版本号（`LaiCuiBa-<版本>-<平台>.<扩展名>`），多个版本可以并存：

- `LaiCuiBa-<版本>-windows-x64.zip` —— Windows 桌面版，解压后运行 `LaiCuiBa.exe`。
- `LaiCuiBa-<版本>-android-arm64-v8a.apk` —— Android arm64（多数现代手机与电视）。
- `LaiCuiBa-<版本>-android-armeabi-v7a.apk` —— Android 32 位 ARM（较老设备）。

Android 包已内置 Python 与 mpv。catvod `.js` 片源还需要从「猫源」设置行安装原版的 18.20.4 `libnode.so`，详见 [Android](#android)。想从源码构建请看 [运行](#run)。

### 内测版（GPLv3）

`develop` 分支的内测包也发布在同一个 [Releases 页面](https://github.com/zhujinrun/LaiCuiBa/releases)，版本号形如 `vX.Y.Z-dev.1`、`vX.Y.Z-dev.2`，带有 **Pre-release** 标记。内测版包含 TVBox 兼容环境和较新的测试改动，不属于正式版，也不会向正式版用户推送更新；在 Releases 页面找到最新一条 Pre-release，按同样的平台文件名下载即可。

## 快速开始

1. **添加片源。** 在资源页打开「添加资源」，选择类型：粘贴 catvod / TVBox 订阅地址、填 Emby / Jellyfin 服务器、填直播列表地址，或导入本地文件 / 文件夹。九个入口与原版一致；导入类操作完全在本机完成。
2. **等待实测探针。** 添加片源会触发真实的 HTTP 探测，资源页显示实测站点数量——不编造数字。探测失败的源会如实标出。
3. **配置猫源（可选）。** 设置 →「猫源配置与网盘登录」→「猫源配置网页」：选中已配置的猫源后，App 用系统浏览器打开它的 `/website`。登录由源站自行保存，App 不保存登录态。Android 上若 catvod `.js` 片源不可用，在同一子页安装原版的 `libnode.so`。
4. **浏览与播放。** 从资源页或首页打开影片、选集后播放，所有 seek 都走统一的 `PlaybackClock`。轨道、字幕、画面比例与弹幕控制在播放栏里；片头片尾跳过需主动开启。

应用不预置任何内容：没配置片源时你会看到空状态与重试按钮，而不是示例内容。

## 为什么选择 LaiCuiBa

- **真实片源，真的在跑** —— catvod、Python 蜘蛛、TVBox `.js`、Emby / Jellyfin 与直播列表各自使用对应的运行时。新增片源会触发实测探针；资源页显示实测站点数量，绝不是占位数字。
- **播放稳得住** —— 所有 seek 都经过统一的 `PlaybackClock`，HLS 广告在送入 mpv 前被剥离，片头片尾跳过只在你主动启用时生效。轨道、字幕、画面比例与弹幕全部打通。
- **不造假数据** —— 没有演示片库。什么都没配置时，你得到的是诚实的空状态与重试按钮，而不是示例内容。尚未实现的功能会明确写 `本版未接入`，而不是假装能用。
- **一套 UI，从手机到桌面** —— 首页、资源、收藏、历史、设置、详情与搜索在 Windows、平板和手机上都会重新排版；大屏支持遥控器焦点导航，手机端使用紧凑工具栏。

## 截图

以下截图全部来自真实桌面运行，使用真实 catvod 片源 —— 没有任何种子数据或模拟内容。

**首页** —— 轮播、继续观看、直播分类

![LaiCuiBa 首页](docs/screenshots/home.jpg)

**资源** —— 实测片源列表

![LaiCuiBa 资源页](docs/screenshots/resources.jpg)

**详情** —— 元信息、简介、剧集、演职员

![LaiCuiBa 详情页](docs/screenshots/detail.jpg)

**播放** —— mpv 与完整控制栏

![LaiCuiBa 播放页](docs/screenshots/player.jpg)

**收藏与历史** —— 追剧列表与真实观看进度

![LaiCuiBa 收藏页](docs/screenshots/favorites.jpg)

![LaiCuiBa 历史页](docs/screenshots/history.jpg)

**设置** —— 外观、播放、媒体徽章、猫源登录

![LaiCuiBa 设置页](docs/screenshots/settings.jpg)

## 当前状态

应用可在 Windows 上运行（并有 Android 构建）。片源接入、播放链路与设置页全部基于真实数据。

仍有诚实的空白：Android 上的 ijk/exo/mdk 内核、WebDAV 同步、Bangumi / 豆瓣抓取，以及下载引擎（下载对话框会把真实链接交给外部工具）。完整的模块地图与阶段状态见 `ARCHITECTURE.md`。

## 环境要求

| 组件 | 版本 | 为什么锁定 |
| --- | --- | --- |
| Flutter | **3.44.9** | 与原版构建使用同一框架修订（`6b182d2`） |
| Dart | **3.12.2** | 随 Flutter 3.44.9 一起发布 |
| Visual Studio 2022 + "使用 C++ 的桌面开发" | 17.x | Windows 运行器 |
| Node.js | **18.x** | catvod / TVBox `.js` 片源宿主 |
| Python | **3.11.x** | Python 蜘蛛宿主 |

Node 与 Python 二进制**不入库** —— `tool/sync_runtime.sh` 从本机版本管理器组装出被 git 忽略的便携副本（可用 `LAI_CUI_BA_NODE` / `LAI_CUI_BA_PYTHON` 覆盖）。缺少它们时，对应片源类型会保持不可用，相关页面会明确提示。

Flutter/Dart 版本锁定在三处，必须保持一致：

- `.fvmrc` —— 供 FVM 读取
- `.flutter-version` —— 供其他版本管理器读取的纯文本
- `pubspec.yaml` —— `environment.sdk` / `environment.flutter`

构建前检查当前工具链：

```bash
dart run tool/verify_toolchain.dart
```

如果有任何偏差，它会非零退出并告诉你该装什么。这里的 Flutter 版本差异不是小事：Material 3 的度量与文本排版在不同小版本之间会变化，导致 `.probe/` 中的截图对比失效。

## 运行

```bash
flutter pub get
bash tool/sync_runtime.sh      # 组装 Node 18 / Python 3.11 运行时
flutter run -d windows          # 热重载
flutter build windows --debug   # build/windows/x64/runner/Debug/LaiCuiBa.exe
flutter test                    # 全量测试（875 个）
```

### 发布构建

`flutter build` **不会**打包 Node / Python。`RuntimePaths.resolve` 与 `PyRuntimePaths.resolve` 会先找 `<exe 目录>/runtime/`，再回退到 `<cwd>/assets/runtime/`。`flutter run` 的工作目录是项目根目录，所以回退能生效；打包后的应用不会，所以运行时必须拷到 exe 旁边。顺序很重要 —— 构建会重建该目录，所以要**在构建之后**同步：

```bash
flutter build windows --release   # → build/windows/x64/runner/Release/LaiCuiBa.exe
bash tool/sync_runtime.sh --release  # → Release/runtime/{node,python,pyhost}/
# 把 build/windows/x64/runner/Release 打包压缩，就是可用的分发包
```

`--release` 只把已组装好的运行时拷进 Release（很快，不跑 pip install），并验证 Node / Python 能启动。如果 `assets/runtime/` 是空的，先完整跑一次 `bash tool/sync_runtime.sh`。推送 `vX.Y.Z` tag 时，CI 的 `.github/workflows/release.yml` 会执行同样的步骤；任一步跳过，应用能启动，但所有片源都会报不可用。

### Android

Android 不需要单独拷贝运行时：Python 3.11 由 Chaquopy 编译进 APK，mpv 由 `media_kit` 打包。catvod `.js` 片源仍需要用户从「猫源」设置行安装原版的 18.20.4 `libnode.so`（按 ABI 做 SHA256 校验）；不装的话这类片源会保持不可用。

Release 会出两个 APK，对应原版的 x64 / x32 构建：

```bash
# Chaquopy 需要明确的 abiFilters，而 AGP 不允许它与 splits.abi 共存，
# 所以分别按 ABI 构建，而不是用 --split-per-abi。
for spec in android-arm64:arm64-v8a android-arm:armeabi-v7a; do
  platform="${spec%%:*}"; abi="${spec##*:}"
  flutter build apk --release --target-platform="$platform" \
    -Pdisable-abi-filtering=true
  cp build/app/outputs/flutter-apk/app-release.apk "app-$abi.apk"
done
```

CI 里的 `.github/workflows/release.yml` 会用固定的 CPython 3.11（通过 `LAI_CUI_BA_BUILD_PYTHON` 传入）执行同样的两次构建，并把两个 APK 附到 GitHub Release 上。

## 目录结构

```
lib/
  core/       主题 token（颜色、度量、字体排版）
  models/     领域模型
  services/   数据源与运行时；没有演示片库
  ui/
    shell.dart          侧边栏 + 顶栏 + 页面切换
    pages/              首页、资源、收藏、历史、设置、详情、搜索
    widgets/            轮播横幅、媒体卡片、海报图、播放面板
tool/          开发脚本、运行时同步、在线自检、发布检查
docs/screenshots/  本 README 使用的真实桌面截图
windows/       Win32 运行器，无边框窗口
android/       Android 运行器（手机 / TV）
assets/fonts/  LcbSerif（SIL OFL 1.1）
```

两个探针目录用途不同：

- `.probe/`（本目录）保存从运行中的应用截取的截图。
- `../.probe/` 保存逆向取证材料：原版的像素基线、提取出的源文件清单、`so_strings_utf16.txt`，以及窗口自动化脚本（`win.py`、`shot_win.py`、`click_at.py`）。

## 常见问题

**资源页为什么是空的？** 因为没配置片源，应用不会预置演示内容。通过「添加资源」添加真实片源（见[快速开始](#快速开始)）；空状态里的重试按钮就是为此准备的。

**首页提示 Node.js 缺失。** catvod / TVBox `.js` 片源需要 Node 运行时。按引导进入 设置 →「猫源配置与网盘登录」→「Node.js 运行环境」。Android 上会安装原版经过 SHA256 校验的 `libnode.so`；桌面端把 Node 18 运行时放到 `assets/runtime/node/`。

**猫源配置网页打不开。** 需要先配置一个猫源；打开的是该源的 `/website`，用**系统浏览器**而非内嵌视图。登录由源站自行保存，App 不保存登录态。没有猫源就先添加一个。

**某个源显示 0 个站点 / 探测失败。** 探针发起了真实的 HTTP 请求但没拿到可用响应。检查订阅地址在本机是否可达，然后重试。资源页上的数字是实测的，不是缓存占位。

**检查更新失败或一直转。** 检查依次尝试 `gh-proxy.org` 代理和 GitHub API 直连，第一条线路不通会自动换第二条；全部失败才在手动检查里显示错误，启动检查则静默跳过。「下载更新」走同一加速代理，「复制官方下载地址」给的始终是 GitHub 原链接。检查过程不上传任何数据。

**播放失败且左上角没有媒体徽章。** 这是有意为之：徽章只在播放正常时显示，失败态不画假标。先检查片源地址；播放器报错时会如实显示错误文案，不会掩盖。

**能在 Windows 上边运行边构建吗？** 不行——运行中的程序占着 `LaiCuiBa.exe`，构建会失败。先关掉应用，或者只用不碰 exe 的 `flutter test` / `flutter analyze`。

## 致谢

- [BieCuiLe](https://github.com/hjsdjko/biecui) 1.0.6 —— 本项目复刻其界面与导航的原版。不共享任何代码；原版是 Flutter AOT snapshot。
- [media_kit](https://github.com/media-kit/media-kit) 与 libmpv —— 通过 `media_kit_libs_video` 打包的播放内核。
- `assets/fonts/` 中随附的 SIL OFL 1.1 标题字体。

## 文档与发布

- `CONTRIBUTING.md` —— 环境、检查与 PR 流程。
- `ARCHITECTURE.md` —— 模块地图、重建限制、阶段路线图，以及用于对齐原版的实测参数。
- `CHANGELOG.md` —— 采用 Keep a Changelog 格式；GitHub Release 会读取与推送 tag 同名的那一节。更新日志用中文写给用户看，不写实现细节。

发布由 tag 驱动：推送 `vX.Y.Z` 会触发 `.github/workflows/release.yml`，它检查版本与 changelog、构建 Windows x64 包与 Android APK，并用对应 changelog 节发布 Release。维护者手动推送并打 tag；agent 不会代做。

## 许可证

MIT —— 见 [LICENSE](LICENSE)。来催吧独立于原版「别催了」1.0.6，与其不共享代码。随包分发的第三方组件保留各自许可：media_kit 的 `libmpv`、OFL 授权的标题字体，以及组装的 Node / Python 运行时。

另有一个随包分发、但不是本项目产物的二进制：`assets/tvbox-host.apk`，即桌面端运行 `csp_*` jar 源所需的安卓宿主。它是「别催了」1.0.6 宿主的改包名（`app.laicuiba.tv`）加重签版本，目前还不能从本仓库源码复现。它的来源、签名与再分发范围见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
