#!/usr/bin/env python3
"""The packaging rules for the four rclone engines, checked in the repo.

Run from the repo root: python tool/test_packaging.py
"""
from __future__ import annotations

import json
import os
import re
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(path: str) -> str:
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


class Windows(unittest.TestCase):
    def test_cmake_installs_the_older_libraries_beside_the_app(self):
        text = read("app/windows/CMakeLists.txt")
        self.assertIn('librclone/engines', text)
        self.assertIn('file(GLOB LIBRCLONE_OLDER_DLLS', text)
        self.assertRegex(text, r'install\(FILES[^)]*DESTINATION'
                         r'[^)]*/engines', re.S)
        self.assertNotRegex(text, r'install\(DIRECTORY[^)]*engines')

    def test_installer_includes_sweeps_and_kills_the_new_files(self):
        text = read("app/windows/installer/airclone.iss")
        self.assertIn("[InstallDelete]", text)
        self.assertRegex(text, r'\[InstallDelete\][^\[]*engines')
        self.assertRegex(text, r'Source: "\{#SourceDir\}\\?\*"[^\n]*recursesubdirs')
        self.assertIn('Type: filesandordirs; Name: "{app}"', text)
        self.assertIn("TerminateProcessesInAppDir", text)


class Linux(unittest.TestCase):
    def test_cmake_installs_the_older_libraries_into_engines(self):
        text = read("app/linux/CMakeLists.txt")
        self.assertIn("librclone/engines", text)
        self.assertIn("file(GLOB LIBRCLONE_OLDER_SOS", text)
        self.assertRegex(text, r'install\(FILES[^)]*DESTINATION'
                         r'[^)]*/engines', re.S)
        self.assertNotRegex(text, r'install\(DIRECTORY[^)]*engines')

    def test_appimage_stashes_engine_files_from_patchelf(self):
        text = read("dev/linux/build-appimage.sh")
        self.assertIn('ENGINE_STASH="$WORK/engine-stash"', text)
        self.assertIn('mv "$APPDIR/usr/bin/engines" "$ENGINE_STASH/engines"',
                      text)
        self.assertIn('mv "$ENGINE_STASH/engines" "$APPDIR/usr/bin/engines"',
                      text)
        self.assertIn('mv "$ENGINE_STASH/$file" "$APPDIR/usr/bin/$file"', text)


class Release(unittest.TestCase):
    def setUp(self):
        self.text = read(".github/workflows/release.yml")

    def test_librclone_builds_four_versions_and_caches_by_go_and_script(self):
        text = self.text
        self.assertIn("tool/build_desktop_libraries.py --platform", text)
        self.assertIn("--reuse", text)
        self.assertIn("steps.go.outputs.version", text)
        self.assertIn("runner.arch", text)
        self.assertIn("steps.toolchain.outputs.id", text)
        self.assertIn("clang --version", text)
        self.assertIn("xcodebuild -version", text)
        self.assertIn("hashFiles('dev/rclone-versions.json', "
                      "'tool/build_desktop_libraries.py')", text)
        self.assertIn("tool/desktop_engines.py check-libraries", text)
        self.assertIn("tool/desktop_engines.py programs --triple windows-amd64",
                      text)
        self.assertIn('tool/desktop_engines.py programs --triple "linux-', text)
        self.assertIn("tool/desktop_engines.py programs --triple osx-universal",
                      text)
        standalone = read(".github/workflows/librclone.yml")
        self.assertIn("runner.arch", standalone)
        self.assertIn("steps.toolchain.outputs.id", standalone)

    def test_mac_engines_live_in_resources_engines_not_macos(self):
        self.assertIn("Contents/Resources/engines", self.text)
        self.assertNotIn("Contents/MacOS/engines", self.text)
        self.assertIn('for f in "$APP/Contents/Resources/engines"/*',
                      self.text)
        engine = read("tool/release_engine.py")
        self.assertIn("Airclone.app/Contents/Resources/engines", engine)
        self.assertNotIn("Airclone.app/Contents/MacOS/engines", engine)

    def test_each_platform_prints_finished_file_sizes_in_bytes(self):
        self.assertGreaterEqual(
            self.text.count("- name: Release file sizes (bytes)"), 4)
        self.assertGreaterEqual(
            self.text.count("printf 'SIZE %s %s\\n'"), 4)

    def test_every_finished_package_is_verified_from_what_is_shipped(self):
        text = self.text
        # Windows zip, installer, MSIX.
        self.assertIn('desktop_engines.py verify --platform windows --root "$dir" --run',
                      text)
        self.assertIn('desktop_engines.py verify --platform windows --root "$dir" --store --run',
                      text)
        # Linux tar.gz, AppImage, installed Flatpak.
        self.assertIn('desktop_engines.py verify --platform linux --root "$tmp" --run',
                      text)
        self.assertIn('desktop_engines.py verify --platform linux --root squashfs-root/usr/bin --run',
                      text)
        self.assertIn('desktop_engines.py verify --platform linux --root "$root" --store --run',
                      text)
        # macOS zip, stapled zip, DMG.
        self.assertGreaterEqual(
            text.count('desktop_engines.py verify --platform macos --root'), 3)

    def test_hashes_are_written_after_signing(self):
        text = self.text
        windows = text.index("        run: python tool/desktop_engines.py write-list --platform windows")
        signing = text.index("Sign app binary (Azure Trusted Signing)")
        self.assertLess(signing, windows)
        # On macOS the write happens inside the codesign step BEFORE the outer
        # app is signed (otherwise engines.json would break the app's seal).
        codesign = text.index("- name: Codesign (Hardened Runtime)")
        write = text.index("write-list --platform macos", codesign)
        outer = text.index('--sign "$CODESIGN_IDENTITY" "$APP"', codesign)
        self.assertLess(write, outer)
        self.assertIn("write-list --platform macos", text)

    def test_notarization_bounds_are_raised_to_45_minutes(self):
        text = self.text
        self.assertEqual(text.count("timeout-minutes: 45"), 2)
        self.assertEqual(text.count("NOTARY_TIMEOUT: 35m"), 2)
        self.assertNotIn("NOTARY_TIMEOUT: 20m", text)
        macos = text[text.index("  macos:"):text.index("  android:")]
        self.assertIn("timeout-minutes: 120", macos)

    def test_the_dmg_uses_the_lzma_format_its_minimum_macos_supports(self):
        self.assertIn("-format ULMO airclone-macos.dmg", self.text)
        self.assertIn("MACOSX_DEPLOYMENT_TARGET = 13.0",
                      read("app/macos/Runner.xcodeproj/project.pbxproj"))
        self.assertIn("SolidCompression=yes",
                      read("app/windows/installer/airclone.iss"))

    def test_a_test_beta_stays_out_of_the_flatpak(self):
        text = self.text
        self.assertIn("Keep the stable rclone for the Flatpak", text)
        self.assertIn("Keep a test beta out of the Flatpak", text)
        self.assertIn("rm -f \"$BUNDLE/rclone-beta.json\"", text)

    def test_librclone_standalone_gate_covers_all_four(self):
        text = read(".github/workflows/librclone.yml")
        self.assertIn("tool/build_desktop_libraries.py", text)
        self.assertIn("tool/desktop_engines.py check-libraries", text)
        self.assertIn("librclone_integration_test.dart", text)
        self.assertIn("old_engine_guard_librclone_test.dart", text)
        self.assertIn(r'librclone-*.${{ matrix.ext }}', text)

    def test_ci_runs_the_new_tool_tests_and_windows_fetch(self):
        text = read(".github/workflows/ci.yml")
        self.assertIn("python tool/test_desktop_engines.py", text)
        self.assertIn("python tool/test_packaging.py", text)
        self.assertIn("The four pinned Windows engines fetch", text)

    def test_ci_checks_the_source_flatpak_recipe_cheaply(self):
        text = read(".github/workflows/ci.yml")
        self.assertIn("python tool/flathub_recipe.py check", text)
        self.assertIn("python tool/test_flathub_recipe.py", text)
        self.assertIn("flatpak-builder-lint", text)
        self.assertIn("manifest /mnt/com.gigaionllc.airclone.yaml", text)

    def test_ci_checks_the_fdroid_recipe_and_hooks_against_the_pins(self):
        text = read(".github/workflows/ci.yml")
        self.assertIn("python tool/test_fdroid_hooks.py", text)
        self.assertIn("python tool/test_fdroid_recipe.py", text)
        self.assertIn("dev/fdroid/com.gigaionllc.airclone.yml",
                      read("tool/fdroid_recipe.py"))


class IosEngines(unittest.TestCase):
    def setUp(self):
        sys.path.insert(0, os.path.join(ROOT, "tool"))
        import engine_versions
        self.ev = engine_versions
        self.data = engine_versions.read()
        self.older = [v["version"] for v in self.data["older"]]

    def test_platform_lists_come_from_the_one_pin_file(self):
        current = self.data["current"]["version"]
        self.assertEqual(
            [v["version"] for v in self.ev.versions_for(self.data, "ios")],
            [current, self.older[0]])
        for platform in ("windows", "macos", "linux", "android"):
            self.assertEqual(
                [v["version"] for v in self.ev.versions_for(self.data, platform)],
                [current, *self.older])

    def test_a_wrong_or_missing_engine_in_a_platform_list_is_refused(self):
        wrong = json.loads(json.dumps(self.data))
        wrong["platforms"]["ios"].append("older9")
        with self.assertRaises(AssertionError):
            self.ev.validate(wrong)
        empty = json.loads(json.dumps(self.data))
        empty["platforms"]["ios"] = []
        with self.assertRaises(AssertionError):
            self.ev.validate(empty)
        no_current = json.loads(json.dumps(self.data))
        no_current["platforms"]["ios"] = ["older1"]
        with self.assertRaises(AssertionError):
            self.ev.validate(no_current)

    def test_the_ios_build_and_check_use_the_platform_list_and_size_guard(self):
        build = read("dev/ios/build-librclone-ios.sh")
        check = read("dev/ios/check-engines.sh")
        self.assertIn("engine_versions.py", build)
        self.assertIn("--platform ios", build)
        self.assertIn('versions_for(data, "ios")', check)
        self.assertIn("is not part of this platform's engines", check)
        self.assertIn("IOS_APP_RAW_LIMIT=220000000", check)
        self.assertIn("200 / 0.906 = 220.7 MB", check)


if __name__ == "__main__":
    unittest.main()
