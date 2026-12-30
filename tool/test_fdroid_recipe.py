#!/usr/bin/env python3
"""Tests for tool/fdroid_recipe.py and the F-Droid recipe's four-engine switch.

Run from the repo root: python3 tool/test_fdroid_recipe.py
"""
from __future__ import annotations

import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

import yaml

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))

import fdroid_hooks as fh  # noqa: E402
import fdroid_recipe as fr  # noqa: E402

RECIPE = ROOT / "dev/fdroid/com.gigaionllc.airclone.yml"


class Recipe(unittest.TestCase):
    def test_the_checked_in_recipe_matches_the_pins_and_app_version(self):
        self.assertEqual(fr.check_recipe(RECIPE, ROOT), [])

    def mutated(self, change) -> list[str]:
        text = RECIPE.read_text(encoding="utf-8")
        changed = change(text)
        self.assertNotEqual(changed, text)
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "recipe.yml"
            path.write_text(changed, encoding="utf-8")
            return fr.check_recipe(path, ROOT)

    def test_missing_older_engines_flag_fails(self):
        problems = self.mutated(
            lambda t: t.replace("--dart-define=AIRCLONE_OLDER_ENGINES=true", ""))
        self.assertTrue(any("AIRCLONE_OLDER_ENGINES=true" in p for p in problems), problems)

    def test_current_only_engine_build_fails(self):
        problems = self.mutated(
            lambda t: t.replace("build_android_engines.py --ndk", "build_android_engines.py --current-only --ndk"))
        self.assertTrue(any("current engine only" in p for p in problems), problems)

    def test_a_hardcoded_rclone_version_fails(self):
        problems = self.mutated(
            lambda t: t.replace("python3 ../tool/build_android_engines.py",
                                "# uses v1.75.2\n      - python3 ../tool/build_android_engines.py"))
        self.assertTrue(any("hardcodes rclone version" in p for p in problems), problems)

    def test_a_hardcoded_rclone_series_fails(self):
        problems = self.mutated(lambda t: t + "\n# only 1.74 is built\n")
        self.assertTrue(any("hardcodes rclone series" in p for p in problems), problems)

    def test_fetching_rclone_outside_the_pinned_script_fails(self):
        problems = self.mutated(
            lambda t: t.replace("python3 ../tool/build_android_engines.py",
                                "curl https://downloads.rclone.org/x && python3 ../tool/build_android_engines.py"))
        self.assertTrue(any("downloads.rclone.org" in p for p in problems), problems)

    def test_a_build_with_the_wrong_abi_fails(self):
        problems = self.mutated(
            lambda t: t.replace("--abis armeabi-v7a", "--abis arm64-v8a", 1))
        self.assertTrue(any("does not use --abis armeabi-v7a" in p for p in problems), problems)

    def test_a_play_mark_in_the_flutter_build_fails(self):
        problems = self.mutated(
            lambda t: t.replace(
                "--dart-define=AIRCLONE_OLDER_ENGINES=true",
                "--dart-define=AIRCLONE_OLDER_ENGINES=true --dart-define=AIRCLONE_PLAY=true",
                1))
        self.assertTrue(any("AIRCLONE_PLAY" in p for p in problems), problems)

    def test_a_stale_app_version_code_fails(self):
        problems = self.mutated(lambda t: t.replace("versionCode: 2188", "versionCode: 2187"))
        self.assertTrue(any("versionCode 2187" in p for p in problems), problems)

    def test_a_too_old_go_fails(self):
        problems = self.mutated(
            lambda t: t.replace("go1.27.5.linux-amd64.tar.gz", "go1.25.9.linux-amd64.tar.gz"))
        self.assertTrue(any("older than rclone" in p for p in problems), problems)

    def test_an_inconsistent_go_toolchain_between_abis_fails(self):
        problems = self.mutated(
            lambda t: t.replace("go1.27.5.linux-amd64.tar.gz",
                                "go1.26.0.linux-amd64.tar.gz", 1))
        self.assertTrue(any("different Go pins" in p or "Go 1.26.0" in p for p in problems), problems)


class OlderEnginesSurviveTheHooks(unittest.TestCase):
    def test_strip_play_keeps_the_older_engines_in_the_apk(self):
        with tempfile.TemporaryDirectory() as d:
            app = Path(d) / "app"
            gradle = app / "android/app/build.gradle.kts"
            gradle.parent.mkdir(parents=True)
            shutil.copyfile(ROOT / "app/android/app/build.gradle.kts", gradle)
            play = app / "android/app/src/play/kotlin/EngineStoreImpl.kt"
            play.parent.mkdir(parents=True)
            play.write_text("// Play library\n", encoding="utf-8")
            fh.strip_play(app)
            text = gradle.read_text(encoding="utf-8")
            self.assertIn("src/noplay/kotlin", text)
            self.assertIn("olderEngines.forEach { jniLibs.srcDir(it) }", text)
            self.assertNotIn("com.google.android.play", text)
            self.assertNotIn("PLAY-BEGIN", text)
            self.assertNotIn("PLAY-END", text)
            self.assertFalse(play.exists())


if __name__ == "__main__":
    unittest.main()
