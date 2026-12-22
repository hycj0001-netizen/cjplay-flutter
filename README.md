# LaiCuiBa

English | [简体中文](README_zh.md)

**A media client you can actually point at your own sources — and it plays.**
A from-scratch Flutter reimplementation of BieCuiLe 1.0.6 (Windows), built to
keep the look and navigation you know while fixing the playback failures the
original cannot escape.

[![CI](https://github.com/zhujinrun/LaiCuiBa/actions/workflows/ci.yml/badge.svg)](https://github.com/zhujinrun/LaiCuiBa/actions/workflows/ci.yml) ![Flutter](https://img.shields.io/badge/Flutter-3.44.9-02569B?logo=flutter) ![Platforms](https://img.shields.io/badge/platforms-Windows%20%7C%20Android-lightgrey) ![Tests](https://img.shields.io/badge/tests-2059%20passing-brightgreen) ![Version](https://img.shields.io/badge/version-0.5.7-blue) ![License](https://img.shields.io/badge/license-MIT-blue)

![LaiCuiBa home — carousel, continue watching, live categories](docs/screenshots/home.jpg)

> LaiCuiBa is an independent project. It shares no code with the original —
> that build is a Flutter AOT snapshot and cannot be decompiled. It ships the
> `libmpv` from `media_kit_libs_video` and the OFL-licensed title typeface;
> Node / Python runtimes are assembled from matching local installations.

---

## Download

Every tagged release ships prebuilt packages on the
[GitHub Releases page](https://github.com/zhujinrun/LaiCuiBa/releases):

Packages are named `LaiCuiBa-<version>-<platform>.<ext>`, so several releases
can be kept side by side:

- `LaiCuiBa-<version>-windows-x64.zip` — Windows desktop; unzip and run `LaiCuiBa.exe`.
- `LaiCuiBa-<version>-android-arm64-v8a.apk` — Android arm64 (most modern phones and TVs).
- `LaiCuiBa-<version>-android-armeabi-v7a.apk` — Android 32-bit ARM (older devices).

The Android packages bundle Python and mpv. Catvod `.js` sources additionally
need the original's 18.20.4 `libnode.so` installed from the 猫源 settings row;
see [Android](#android). To build from source instead, jump to [Run](#run).

### Pre-release builds (GPLv3)

Pre-release builds from `develop` are published on the same
[Releases page](https://github.com/zhujinrun/LaiCuiBa/releases) as
`vX.Y.Z-dev.1`, `vX.Y.Z-dev.2` and so on, marked **Pre-release**. They include
the TVBox compatibility environment and newer test changes, are not official
releases, and are never offered to stable-channel users. Open the newest
pre-release entry and pick the asset matching your platform.

## Quick start

1. **Add a source.** On the Resources page open **添加资源** and pick a source
   type: paste a catvod / TVBox subscription URL, an Emby / Jellyfin server, a
   live playlist URL, or import a local file or folder. The nine entries mirror
   the original's sheet; imports run entirely on your machine.
2. **Wait for the live probe.** Adding a source kicks off a real HTTP probe.
   The resource page reports measured site counts — no numbers are invented.
   A source that fails the probe is shown as such.
3. **Configure cat sources (optional).** Settings → **猫源配置与网盘登录** →
   **猫源配置网页**: pick a configured cat source and the app opens its
   `/website` in your system browser. Logins are stored by the source itself,
   never by the app. On Android, install the original's `libnode.so` from the
   same sub-page if catvod `.js` sources are unavailable.
4. **Browse and play.** Open a title from Resources or Home, pick an episode,
   and playback runs through a single `PlaybackClock`. Track, subtitle, aspect
   ratio and danmaku controls live in the player bar; intro/outro skipping is
   opt-in.

Nothing is seeded: with no sources configured you get an empty state and a
retry button, never sample content.

## Why LaiCuiBa

- **Real sources, really running** — catvod, Python spiders, TVBox `.js`, Emby / Jellyfin and live lists each use their own runtime. Adding one triggers a live probe; the resource page shows measured site counts, never a placeholder.
- **Playback that holds up** — every seek goes through one `PlaybackClock`, HLS ads are stripped before mpv, and intro/outro skipping only applies when you ask for it. Tracks, subtitles, aspect ratio and danmaku are wired through.
- **No fake data** — no demo catalogue. With nothing configured you get an honest empty state and a retry, never sample content. Features that are not implemented say `本版未接入` instead of pretending to work.
- **One UI, phone to desktop** — home, resources, favourites, history, settings, detail and search reflow for Windows, tablets and phones; big-screen focus navigation, compact bars on mobile.

## Screenshots

All captures are from a real desktop run with a live catvod source — no seeded
or mocked content.

**Home** — carousel, continue watching, live categories

![LaiCuiBa home](docs/screenshots/home.jpg)

**Resources** — measured source list

![LaiCuiBa resources](docs/screenshots/resources.jpg)

**Detail** — meta, synopsis, episodes, cast

![LaiCuiBa detail](docs/screenshots/detail.jpg)

**Player** — mpv with the full control bar

![LaiCuiBa player](docs/screenshots/player.jpg)

**Favourites & history** — follow list and real watch progress

![LaiCuiBa favourites](docs/screenshots/favorites.jpg)

![LaiCuiBa history](docs/screenshots/history.jpg)

**Settings** — appearance, playback, media badges, cat-source login

![LaiCuiBa settings](docs/screenshots/settings.jpg)

## Current state

The app runs on Windows (and has an Android runner). Source ingestion, the
playback chain and the settings pages are all backed by real data.

Some areas remain honest gaps: Android ijk/exo/mdk kernels, WebDAV sync,
Bangumi / Douban scraping, and the download engine (the download dialog hands
real links to an external tool instead). See `ARCHITECTURE.md` for the full
module map and phase status.

## Requirements

| Component | Version | Why pinned |
| --- | --- | --- |
| Flutter | **3.44.9** | Same framework revision (`6b182d2`) as the original build |
| Dart | **3.12.2** | Shipped with Flutter 3.44.9 |
| Visual Studio 2022 + "Desktop development with C++" | 17.x | Windows runner |
| Node.js | **18.x** | Catvod / TVBox `.js` source hosts |
| Python | **3.11.x** | Python spider host |

Node and Python binaries are **not** in git — `tool/sync_runtime.sh` assembles
git-ignored portable copies from this machine's version managers (override with
`LAI_CUI_BA_NODE` / `LAI_CUI_BA_PYTHON`). Without them the corresponding source
types stay unavailable and the pages say so.

The Flutter/Dart pin lives in three places and they must agree:

- `.fvmrc` — machine-readable, picked up by FVM
- `.flutter-version` — plain text, picked up by other version managers
- `pubspec.yaml` — `environment.sdk` / `environment.flutter`

Check the active toolchain before you build:

```bash
dart run tool/verify_toolchain.dart
```

It exits non-zero and tells you what to install if anything drifts. Flutter
differences are not cosmetic here: Material 3 metrics and text layout shift
between minors, which invalidates the screenshot comparisons in `.probe/`.

## Run

```bash
flutter pub get
bash tool/sync_runtime.sh      # assemble Node 18 / Python 3.11 runtime
flutter run -d windows          # hot reload
flutter build windows --debug   # build/windows/x64/runner/Debug/LaiCuiBa.exe
flutter test                    # full suite (1329 tests)
```

### Release build

`flutter build` does **not** bundle Node / Python. `RuntimePaths.resolve` and
`PyRuntimePaths.resolve` look in `<exe dir>/runtime/` first, then fall back to
`<cwd>/assets/runtime/`. `flutter run` has the project root as its cwd, so the
fallback works; a packaged app does not, so its runtime must be copied next to
the exe. The order matters — the build recreates that directory, so sync **after**
it:

```bash
flutter build windows --release   # → build/windows/x64/runner/Release/LaiCuiBa.exe
bash tool/sync_runtime.sh --release  # → Release/runtime/{node,python,pyhost}/
# zip build/windows/x64/runner/Release and you have a working distributable
```

`--release` only copies the already-assembled runtimes into Release (fast, no
pip install) and verifies Node / Python can start. Run a full
`bash tool/sync_runtime.sh` once first if `assets/runtime/` is empty. The same
steps run in `.github/workflows/release.yml` when you push a `vX.Y.Z` tag; skip
either and the app starts but every source reports unavailable.

### Android

Android has no separate runtime copy: Python 3.11 is compiled into the APK by
Chaquopy, and mpv is bundled by `media_kit`. Catvod `.js` sources still need the
user to install the original's 18.20.4 `libnode.so` (SHA256-verified per ABI)
from the 猫源 settings row; without it that one source type stays unavailable.

Releases ship two APKs, matching the original's x64 / x32 builds:

```bash
# Chaquopy needs an explicit abiFilters and AGP forbids it with splits.abi,
# so build each ABI separately rather than using --split-per-abi.
for spec in android-arm64:arm64-v8a android-arm:armeabi-v7a; do
  platform="${spec%%:*}"; abi="${spec##*:}"
  flutter build apk --release --target-platform="$platform" \
    -Pdisable-abi-filtering=true
  cp build/app/outputs/flutter-apk/app-release.apk "app-$abi.apk"
done
```

The CI job in `.github/workflows/release.yml` runs the same two builds with a
pinned CPython 3.11 passed as `LAI_CUI_BA_BUILD_PYTHON`, then attaches both APKs
to the GitHub Release.

## Layout

```
lib/
  core/       theme tokens (colors, metrics, typography)
  models/     domain models
  services/   data sources and runtimes; no demo catalogue
  ui/
    shell.dart          sidebar + top bar + page switching
    pages/              home, resources, favourites, history, settings, detail, search
    widgets/            hero banner, media card, poster art, player panels
tool/         developer scripts, runtime sync, live self-checks, release checks
docs/screenshots/  real desktop captures used in this README
windows/      Win32 runner, frameless window
android/      Android runner (phone / TV)
assets/fonts/ LcbSerif (SIL OFL 1.1)
```

Two probe directories serve different purposes:

- `.probe/` (this directory) holds screenshots captured from the running app.
- `../.probe/` holds the reverse-engineering evidence: the original's pixel
  baselines, the extracted source-file inventory, `so_strings_utf16.txt`, and
  the window automation scripts (`win.py`, `shot_win.py`, `click_at.py`).

## FAQ

**Why is the Resources page empty?** No sources are configured, and the app
never seeds demo content. Add a real source via **添加资源** (see
[Quick start](#quick-start)); the empty state has a retry button for this reason.

**The home page says Node.js is missing.** Catvod / TVBox `.js` sources need a
Node runtime. Follow the guide → Settings → **猫源配置与网盘登录** →
**Node.js 运行环境**. On Android this installs the original's SHA256-verified
`libnode.so`; on desktop, put a Node 18 runtime under `assets/runtime/node/`.

**The cat-source config page won't open.** It needs a configured cat source and
opens that source's `/website` in your *system browser*, not an embedded view.
The app does not store logins — the source does. If no cat source is configured,
add one first.

**A source shows zero sites / a failed probe.** The probe made a real HTTP
request and got no usable response. Check the subscription URL is reachable
from this machine, then retry. Numbers on the resource page are measured, not
cached placeholders.

**Update check fails / hangs.** The checker tries `gh-proxy.org` first, then
GitHub's API directly; a blocked first route silently falls through, and a
total failure only shows up in the manual check. **下载更新** opens the asset
through the same proxy; **复制官方下载地址** always copies the original GitHub
URL. Nothing is uploaded during a check.

**Playback fails with no media badges shown.** That is intentional: badges are
only drawn when playback is actually OK. Check the source address first; if the
player reports an error, the error text is shown as-is rather than masked.

**Can I build on Windows while the app is running?** Not reliably — the runner
holds `LaiCuiBa.exe` open and the build fails. Close the running app first, or
use `flutter test` / `flutter analyze`, which don't touch the exe.

## Acknowledgments

- [BieCuiLe](https://github.com/hjsdjko/biecui) 1.0.6 — the original whose look
  and navigation this project reimplements. No code is shared; the original is
  a Flutter AOT snapshot.
- [media_kit](https://github.com/media-kit/media-kit) and libmpv — the playback
  engine, bundled via `media_kit_libs_video`.
- The SIL OFL 1.1 title typeface bundled in `assets/fonts/`.

## Docs and releases

- `CONTRIBUTING.md` — setup, checks and PR workflow.
- `ARCHITECTURE.md` — module map, reconstruction limits, phase roadmap and the
  measured parameters used to match the original.
- `CHANGELOG.md` — Keep a Changelog format; GitHub releases read the section
  whose heading matches the pushed tag. Entries are written in Chinese for the
  in-app update dialog, without implementation details.

Releases are driven by tags: pushing `vX.Y.Z` triggers
`.github/workflows/release.yml`, which checks the version and changelog, builds
the Windows x64 package and Android APK, and publishes a Release from the
matching changelog section. The maintainer pushes and tags manually; the agent
does not.

## License

MIT — see [LICENSE](LICENSE). LaiCuiBa is independent from the original
BieCuiLe 1.0.6 build and shares no code with it. Bundled third-party components
keep their own licenses: `libmpv` via media_kit, the OFL-licensed title font,
and the assembled Node / Python runtimes.

One bundled binary is not ours and not built from this tree:
`assets/tvbox-host.apk`, the Android guest that runs `csp_*` jar spiders on the
desktop build. It is the BieCuiLe 1.0.6 host with the package renamed to
`app.laicuiba.tv` and self-signed, so it cannot be reproduced from source yet.
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) records where it came from and
what that means for redistribution.
