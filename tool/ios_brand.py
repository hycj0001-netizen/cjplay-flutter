#!/usr/bin/env python3
"""cjplay-flutter: brand the Flutter-generated iOS project.

Run from anywhere (python tool/ios_brand.py):
  - AppIcon *: regenerate every Icon-App-*.png from ArcaneIOS' 1024 icon (opaque RGB)
  - LaunchImage *: copy the cjplay brand launch images (rounded icon, 100/200/300) from ArcaneIOS/Resources/ModAssets
  - Info.plist: display/name cjplay, ATS arbitrary loads, background audio, file sharing
  - Runner.xcodeproj: bundle id com.cjplay.app (tests: com.cjplay.app.RunnerTests), iOS deployment target 15.0
  - pubspec.yaml: version 1.0.0+100, description
"""
import json
import os
import plistlib
import shutil

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)                    # cjplay-flutter
WS = os.path.dirname(ROOT)                      # workspace
ARCANE = os.path.join(WS, "ArcaneIOS")
SRC_ICON = os.path.join(ARCANE, "Resources", "Assets.xcassets", "AppIcon.appiconset", "icon-1024.png")
LAUNCH_SRC = os.path.join(ARCANE, "Resources", "ModAssets.xcassets", "LaunchImage.imageset")
IOS = os.path.join(ROOT, "ios")
RUNNER = os.path.join(IOS, "Runner")


def main() -> int:
    # 1) AppIcon
    icon_dir = os.path.join(RUNNER, "Assets.xcassets", "AppIcon.appiconset")
    contents = json.load(open(os.path.join(icon_dir, "Contents.json"), encoding="utf-8"))
    src = Image.open(SRC_ICON).convert("RGB")
    done = 0
    for item in contents.get("images", []):
        fn = item.get("filename")
        if not fn or "size" not in item:
            continue
        w = float(item["size"].split("x")[0])
        scale = float(item.get("scale", "1x").rstrip("x"))
        px = int(round(w * scale))
        src.resize((px, px), Image.LANCZOS).save(os.path.join(icon_dir, fn), "PNG")
        done += 1
    print("AppIcon regenerated:", done, "files")

    # 2) LaunchImage
    li = os.path.join(RUNNER, "Assets.xcassets", "LaunchImage.imageset")
    for n in ("LaunchImage.png", "LaunchImage@2x.png", "LaunchImage@3x.png"):
        shutil.copyfile(os.path.join(LAUNCH_SRC, n), os.path.join(li, n))
    print("LaunchImage copied (cjplay brand, 100/200/300)")

    # 3) Info.plist
    plist_path = os.path.join(RUNNER, "Info.plist")
    pl = plistlib.load(open(plist_path, "rb"))
    pl["CFBundleDisplayName"] = "cjplay"
    pl["CFBundleName"] = "cjplay"
    pl["NSAppTransportSecurity"] = {
        "NSAllowsArbitraryLoads": True,
        "NSAllowsArbitraryLoadsInWebContent": True,
    }
    pl["UIBackgroundModes"] = ["audio"]
    pl["UIFileSharingEnabled"] = True
    pl["LSSupportsOpeningDocumentsInPlace"] = True
    pl["ITSAppUsesNonExemptEncryption"] = False
    pl["UIRequiresFullScreen"] = False
    with open(plist_path, "wb") as f:
        plistlib.dump(pl, f, fmt=plistlib.FMT_XML, sort_keys=False)
    print("Info.plist branded (cjplay, ATS, background audio, file sharing)")

    # 4) Xcode project: bundle id + deployment target
    pbx = os.path.join(IOS, "Runner.xcodeproj", "project.pbxproj")
    t = open(pbx, encoding="utf-8").read()
    n_bundle = t.count("com.cjplay.laiCuiBa")
    t = t.replace("com.cjplay.laiCuiBa", "com.cjplay.app")
    n_dep = t.count("IPHONEOS_DEPLOYMENT_TARGET = 13.0;")
    t = t.replace("IPHONEOS_DEPLOYMENT_TARGET = 13.0;", "IPHONEOS_DEPLOYMENT_TARGET = 15.0;")
    with open(pbx, "w", encoding="utf-8", newline="\n") as f:
        f.write(t)
    print("project.pbxproj: bundle occurrences replaced", n_bundle, ", deployment target 15.0 occurrences", n_dep)

    # 5) pubspec version
    pub = os.path.join(ROOT, "pubspec.yaml")
    t = open(pub, encoding="utf-8").read()
    t = t.replace("version: 0.5.7+33", "version: 1.0.0+100")
    t = t.replace('description: "LaiCuiBa - a self-maintained Flutter desktop media client."',
                  'description: "cjplay - Flutter media client, iOS port of LaiCuiBa (MIT) aligned with BieCuiLe 1.2.0 iOS."')
    with open(pub, "w", encoding="utf-8", newline="\n") as f:
        f.write(t)
    print("pubspec: version 1.0.0+100, description updated")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
