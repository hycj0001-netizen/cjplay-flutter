#!/usr/bin/env python3
"""Guards the user-facing release notes convention."""

from __future__ import annotations

import contextlib
import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ci_release  # noqa: E402


class ReleaseNotesTest(unittest.TestCase):
    def assertRejected(self, body: str) -> None:
        with contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                ci_release.validate_release_notes(body)

    def test_accepts_plain_user_facing_chinese(self) -> None:
        ci_release.validate_release_notes(
            "### 新增\n- 首页新增一键清理缓存，操作后会自动刷新列表。\n\n"
            "### 修复\n- 修复部分手机上收藏页加载慢的问题。"
        )

    def test_keeps_keep_a_changelog_headings_valid(self) -> None:
        ci_release.validate_release_notes("### Added\n- 新增观看历史的批量删除入口。")

    def test_rejects_english_text(self) -> None:
        self.assertRejected("### Added\n- Fixed a crash in the player.")

    def test_rejects_code_markers_and_internal_names(self) -> None:
        for body in (
            "- 修复 `app_update.dart` 里的判断。",
            "- 调整 lib/services/app_update.dart 的选包逻辑。",
            "- 修复 Flutter 播放器崩溃。",
            "- 详见 https://example.com/issue。",
            "- 修复 autoCheckUpdate 开关无效的问题。",
        ):
            with self.subTest(body=body):
                self.assertRejected(body)

    def test_allows_proper_noun_that_looks_like_camel_case(self) -> None:
        ci_release.validate_release_notes(
            "- 添加 uzVideo 插件清单时会自动挑出能用的影视接口和直播列表。"
        )

    def test_still_rejects_actual_code_identifiers(self) -> None:
        self.assertRejected("- 修复 autoCheckUpdate 开关无效的问题。")

    def test_translates_category_headings_for_the_dialog(self) -> None:
        body = "### Added\n- 新增功能。\n### Fixed\n- 修复问题。"
        self.assertEqual(
            ci_release.user_facing_body(body),
            "### 新增\n- 新增功能。\n### 修复\n- 修复问题。",
        )


class VersionCodeTest(unittest.TestCase):
    def assertRejected(self, callable_) -> None:
        with contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                callable_()

    def test_release_and_dev_codes_stay_monotonic(self) -> None:
        codes = [
            ci_release.release_version_code(32),
            ci_release.dev_version_code(32, 1),
            ci_release.dev_version_code(32, 2),
            ci_release.release_version_code(33),
            ci_release.dev_version_code(33, 1),
        ]
        self.assertEqual(codes, [32000, 32001, 32002, 33000, 33001])
        self.assertEqual(codes, sorted(codes))
        self.assertEqual(len(codes), len(set(codes)))

    def test_dev_serial_is_bounded_by_stride(self) -> None:
        self.assertEqual(
            ci_release.dev_version_code(32, ci_release.MAX_DEV_SERIAL),
            32 * ci_release.VERSION_CODE_STRIDE + ci_release.MAX_DEV_SERIAL,
        )
        self.assertRejected(
            lambda: ci_release.dev_version_code(32, ci_release.VERSION_CODE_STRIDE)
        )

    def test_parses_build_ordinal_and_rejects_missing_one(self) -> None:
        self.assertEqual(ci_release.build_number("0.5.6+32"), 32)
        self.assertRejected(lambda: ci_release.build_number("0.5.6"))

    def test_latest_and_previous_release_tag_ignore_dev_tags(self) -> None:
        tags = [
            "v0.5.4",
            "v0.5.5",
            "v0.5.6",
            "v0.5.6-dev.1",
            "v0.5.6-dev.2",
            "v0.5.7-dev.1",
        ]
        self.assertEqual(ci_release.latest_release_tag(tags), "v0.5.6")
        self.assertEqual(
            ci_release.previous_release_tag(tags, "v0.5.6"), "v0.5.5"
        )
        self.assertIsNone(ci_release.previous_release_tag(tags, "v0.5.4"))
        self.assertRejected(lambda: ci_release.latest_release_tag(["v0.5.6-dev.1"]))

    def test_dev_plan_takes_next_serial_for_latest_release(self) -> None:
        tags = [
            "v0.5.5",
            "v0.5.6",
            "v0.5.6-dev.1",
            "v0.5.6-dev.2",
            "v0.5.5-dev.9",
        ]
        plan = ci_release.next_dev_plan(tags, base_build=32)
        self.assertEqual(
            plan,
            {
                "base_tag": "v0.5.6",
                "tag": "v0.5.6-dev.3",
                "version": "0.5.6-dev.3",
                "serial": 3,
                "build_number": 32003,
            },
        )

    def test_dev_plan_follows_the_next_official_tag(self) -> None:
        tags = ["v0.5.6", "v0.5.6-dev.1", "v0.5.7"]
        plan = ci_release.next_dev_plan(tags, base_build=33)
        self.assertEqual(plan["base_tag"], "v0.5.7")
        self.assertEqual(plan["tag"], "v0.5.7-dev.1")
        self.assertEqual(plan["build_number"], 33001)

    def test_dev_plan_rejects_exhausted_serial_range(self) -> None:
        tags = ["v0.5.6", f"v0.5.6-dev.{ci_release.MAX_DEV_SERIAL}"]
        self.assertRejected(lambda: ci_release.next_dev_plan(tags, 32))

    def test_build_bump_requires_strict_increase(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()):
            ci_release.check_build_bump(33, 32)
        self.assertRejected(lambda: ci_release.check_build_bump(32, 32))
        self.assertRejected(lambda: ci_release.check_build_bump(31, 32))


if __name__ == "__main__":
    unittest.main()
