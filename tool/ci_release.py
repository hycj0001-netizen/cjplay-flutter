#!/usr/bin/env python3
"""Small helpers for the tag-driven release and develop pre-release workflows.

They cover the parts that are easy to get wrong in shell one liners: the
pushed tag must describe the version in pubspec.yaml, the release body must
come from the matching CHANGELOG.md section, and develop pre-releases need the
next vX.Y.Z-dev.N serial plus a versionCode that stays above their base
release and below the next one.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBSPEC = ROOT / "pubspec.yaml"
CHANGELOG = ROOT / "CHANGELOG.md"

VERSION_LINE = re.compile(
    r"^version:\s*(?P<version>\d+\.\d+\.\d+(?:\+\d+)?)\s*$", re.MULTILINE
)
TAG = re.compile(r"^v(?P<version>\d+\.\d+\.\d+)$")
BUILD_NUMBER = re.compile(r"^\d+\.\d+\.\d+\+(?P<build>\d+)$")
DEV_TAG = re.compile(r"^v(?P<version>\d+\.\d+\.\d+)-dev\.(?P<serial>\d+)$")

# Android versionCode is shared by release and develop builds:
#   release: build * STRIDE
#   develop: build * STRIDE + dev serial
# Keeping the dev serial below STRIDE guarantees every dev build of a release
# sorts below the next official release while staying above its own base.
VERSION_CODE_STRIDE = 1000
MAX_DEV_SERIAL = VERSION_CODE_STRIDE - 1
MAX_VERSION_CODE = 2_100_000_000

# The release body is rendered verbatim in the app's 版本更新 dialog, so it
# has to read like user-facing Chinese, not a commit message. Keep a Changelog
# categories stay machine-friendly in CHANGELOG.md and are translated when the
# body is generated.
CJK = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]")
CATEGORY_HEADINGS = {
    "added": "新增",
    "changed": "调整",
    "deprecated": "弃用",
    "removed": "移除",
    "fixed": "修复",
    "security": "安全",
}
HEADING = re.compile(r"^#{2,6}\s+(.+?)\s*$")
RAW_URL = re.compile(r"https?://", re.IGNORECASE)
SOURCE_PATH = re.compile(
    r"(?:^|[^\w])(?:lib|tool|test|src|assets|build|android|ios|windows|node_modules)/",
    re.IGNORECASE,
)
CODE_IDENTIFIER = re.compile(
    r"`"
    r"|\b[a-z]+[A-Z][A-Za-z]*\b"
    r"|\b[a-z]+_[a-z_]+\b"
    r"|\b\w+\.(?:dart|py|yaml|yml|kts|js|json|txt|so|apk|zip)\b",
)
# Names users see in their source list. They look like camelCase identifiers to
# the check above, but are proper nouns in release notes and stay verbatim.
ALLOWED_PROPER_NOUNS = re.compile(r"\buzVideo\b", re.IGNORECASE)
INTERNAL_TERM = re.compile(
    r"\b(?:flutter|dart|chaquopy|jni|pigeon|url_launcher|gh[- ]?proxy|ghfast"
    r"|sha256|keystore|pubspec|node_modules|api|sdk|apk|x86_64|arm64|armv7|ci)\b",
    re.IGNORECASE,
)


def fail(message: str) -> None:
    print(f"ci_release: {message}", file=sys.stderr)
    raise SystemExit(1)


def pubspec_version(path: Path = PUBSPEC) -> str:
    text = path.read_text(encoding="utf-8")
    match = VERSION_LINE.search(text)
    if match is None:
        fail(f"{path} has no semantic version line")
    return match.group("version")


def base_version(version: str) -> str:
    return version.split("+", 1)[0]


def build_number(version: str) -> int:
    match = BUILD_NUMBER.fullmatch(version)
    if match is None:
        fail(f"version {version!r} has no +build ordinal")
    return int(match.group("build"))


def pubspec_build(path: Path = PUBSPEC) -> int:
    return build_number(pubspec_version(path))


def release_version_code(build: int) -> int:
    if build < 1:
        fail(f"build number {build} must be positive")
    code = build * VERSION_CODE_STRIDE
    if code > MAX_VERSION_CODE:
        fail(f"versionCode {code} exceeds Android maximum {MAX_VERSION_CODE}")
    return code


def dev_version_code(build: int, serial: int) -> int:
    if not 1 <= serial <= MAX_DEV_SERIAL:
        fail(f"dev serial {serial} must be between 1 and {MAX_DEV_SERIAL}")
    return release_version_code(build) + serial


def _release_key(tag: str) -> tuple[int, int, int]:
    match = TAG.fullmatch(tag)
    if match is None:
        fail(f"tag {tag!r} must look like vX.Y.Z")
    major, minor, patch = match.group("version").split(".")
    return int(major), int(minor), int(patch)


def latest_release_tag(tags: list[str]) -> str:
    official = [tag.strip() for tag in tags if TAG.fullmatch(tag.strip())]
    if not official:
        fail("no official release tag (vX.Y.Z) found")
    return max(official, key=_release_key)


def previous_release_tag(tags: list[str], current: str) -> str | None:
    current_key = _release_key(current)
    earlier = [
        tag.strip()
        for tag in tags
        if TAG.fullmatch(tag.strip()) and _release_key(tag.strip()) < current_key
    ]
    return max(earlier, key=_release_key) if earlier else None


def next_dev_plan(tags: list[str], base_build: int) -> dict[str, str | int]:
    base_tag = latest_release_tag(tags)
    base = TAG.fullmatch(base_tag)
    assert base is not None
    base_version = base.group("version")
    serials: list[int] = []
    for tag in tags:
        match = DEV_TAG.fullmatch(tag.strip())
        if match is not None and match.group("version") == base_version:
            serials.append(int(match.group("serial")))
    serial = max(serials, default=0) + 1
    if serial > MAX_DEV_SERIAL:
        fail(f"dev serial {serial} exceeds {MAX_DEV_SERIAL} for {base_tag}")
    version = f"{base_version}-dev.{serial}"
    return {
        "base_tag": base_tag,
        "tag": f"v{version}",
        "version": version,
        "serial": serial,
        "build_number": dev_version_code(base_build, serial),
    }


def check_build_bump(current_build: int, previous_build: int) -> None:
    if current_build <= previous_build:
        fail(
            f"pubspec build number {current_build} must be greater than "
            f"the previous release's {previous_build}"
        )
    print(f"build number {current_build} is newer than {previous_build}")


def read_tag_lines() -> list[str]:
    return [line.strip() for line in sys.stdin if line.strip()]


def check_tag(tag: str) -> None:
    match = TAG.fullmatch(tag)
    if match is None:
        fail(f"tag {tag!r} must look like vX.Y.Z")
    expected = base_version(pubspec_version())
    if match.group("version") != expected:
        fail(f"tag {tag!r} does not match pubspec version {expected}")
    print(f"tag {tag} matches pubspec version {expected}")


def changelog_body(version: str) -> str:
    text = CHANGELOG.read_text(encoding="utf-8")
    pattern = re.compile(
        r"^## \[" + re.escape(version) + r"\][^\n]*\n(?P<body>.*?)"
        r"(?=^## \[|\Z)",
        re.MULTILINE | re.DOTALL,
    )
    match = pattern.search(text)
    if match is None:
        fail(f"CHANGELOG.md has no section for {version}")
    body = match.group("body").strip()
    if not body:
        fail(f"CHANGELOG.md section for {version} is empty")
    return body


def validate_release_notes(body: str) -> None:
    """Reject notes that are not readable Chinese for end users.

    Only objective markers are checked: a line without Chinese, inline code,
    raw URLs/paths, camelCase/snake_case identifiers and known internal
    component names. Whether a Chinese sentence still reads like marketing
    copy is a review decision, not something a regex can settle.
    """
    problems: list[str] = []
    for number, line in enumerate(body.splitlines(), 1):
        text = line.strip()
        if not text:
            continue
        heading = HEADING.match(text)
        if heading is not None:
            label = heading.group(1)
            if label.lower() not in CATEGORY_HEADINGS and not CJK.search(label):
                problems.append(f"line {number}: heading must be Chinese")
            continue
        if not CJK.search(text):
            reason = "no Chinese characters"
        elif RAW_URL.search(text):
            reason = "raw URL"
        elif SOURCE_PATH.search(text):
            reason = "source path"
        elif CODE_IDENTIFIER.search(ALLOWED_PROPER_NOUNS.sub("", text)):
            reason = "code identifier or backticks"
        elif INTERNAL_TERM.search(text):
            reason = "internal implementation name"
        else:
            continue
        problems.append(f"line {number}: {reason} ({text[:60]})")
    if problems:
        fail(
            "release notes must be Chinese and user-facing:\n  "
            + "\n  ".join(problems)
        )


def user_facing_body(body: str) -> str:
    """Translate Keep a Changelog category labels for the in-app dialog."""
    return re.sub(
        r"^(#{2,6})\s+(Added|Changed|Deprecated|Removed|Fixed|Security)\s*$",
        lambda match: f"{match.group(1)} {CATEGORY_HEADINGS[match.group(2).lower()]}",
        body,
        flags=re.MULTILINE | re.IGNORECASE,
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("version")

    check = sub.add_parser("check-tag")
    check.add_argument("tag")

    body = sub.add_parser("release-body")
    body.add_argument("version")
    body.add_argument("--output", type=Path)

    sub.add_parser("latest-release-tag")

    previous = sub.add_parser("previous-release-tag")
    previous.add_argument("current")

    build = sub.add_parser("build-number")
    build.add_argument("--pubspec", type=Path, default=PUBSPEC)

    code = sub.add_parser("version-code")
    code.add_argument("--pubspec", type=Path, default=PUBSPEC)

    plan = sub.add_parser("dev-plan")
    plan.add_argument("--base-build", type=int, required=True)

    bump = sub.add_parser("check-build-bump")
    bump.add_argument("previous", type=int)

    args = parser.parse_args()
    if args.command == "version":
        print(base_version(pubspec_version()))
        return
    if args.command == "check-tag":
        check_tag(args.tag)
        return
    if args.command == "latest-release-tag":
        print(latest_release_tag(read_tag_lines()))
        return
    if args.command == "previous-release-tag":
        previous_tag = previous_release_tag(read_tag_lines(), args.current)
        if previous_tag is not None:
            print(previous_tag)
        return
    if args.command == "build-number":
        print(pubspec_build(args.pubspec))
        return
    if args.command == "version-code":
        print(release_version_code(pubspec_build(args.pubspec)))
        return
    if args.command == "dev-plan":
        for key, value in next_dev_plan(read_tag_lines(), args.base_build).items():
            print(f"{key}={value}")
        return
    if args.command == "check-build-bump":
        check_build_bump(pubspec_build(), args.previous)
        return

    text = changelog_body(args.version)
    validate_release_notes(text)
    text = user_facing_body(text)
    if args.output is None:
        sys.stdout.write(text + "\n")
    else:
        args.output.write_text(text + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
