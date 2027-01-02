#!/usr/bin/env python3
"""Tests for tool/flathub_recipe.py (the source Flatpak recipe).

Run from the repo root: python3 tool/test_flathub_recipe.py
"""
from __future__ import annotations

import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import yaml

import flathub_recipe as fr


def copy_recipe(dst: Path) -> None:
    root = fr.ROOT
    shutil.copytree(root / "app/linux/flathub", dst / "app/linux/flathub")
    (dst / "dev").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / "dev/rclone-versions.json",
                    dst / "dev/rclone-versions.json")
    (dst / "app").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / "app/pubspec.lock", dst / "app/pubspec.lock")
    (dst / "packages/airclone_wire").mkdir(parents=True)
    shutil.copyfile(root / "packages/airclone_wire/pubspec.lock",
                    dst / "packages/airclone_wire/pubspec.lock")


class CheckRecipe(unittest.TestCase):
    def test_the_checked_in_recipe_passes(self):
        self.assertEqual(fr.check(fr.ROOT), [])

    def test_an_unpinned_rclone_version_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/com.gigaionllc.airclone.yaml"
            text = path.read_text()
            text = text.replace("name: rclone-v1.73.5", "name: rclone-v1.60.0")
            path.write_text(text)
            problems = fr.check(root)
            self.assertTrue(any("lacks rclone modules" in p for p in problems), problems)
            self.assertTrue(any("unpinned rclone modules" in p for p in problems), problems)

    def test_an_rclone_tag_must_match_the_pin(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/flatpak-flutter.yaml"
            text = path.read_text()
            text = text.replace("tag: v1.76.1", "tag: v1.75.2", 1)
            path.write_text(text)
            problems = fr.check(root)
            self.assertTrue(any("tag is v1.75.2, pin is v1.76.1" in p
                                for p in problems), problems)

    def test_a_network_build_step_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/flatpak-flutter.yaml"
            doc = yaml.safe_load(path.read_text())
            doc["modules"][0]["build-options"] = {"build-args": ["--share=network"]}
            path.write_text(yaml.safe_dump(doc, sort_keys=False))
            problems = fr.check(root)
            self.assertTrue(any("enables network in build" in p for p in problems), problems)

    def test_a_local_directory_source_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/flatpak-flutter.yaml"
            doc = yaml.safe_load(path.read_text())
            doc["modules"][-1]["sources"].append({"type": "dir", "path": "."})
            path.write_text(yaml.safe_dump(doc, sort_keys=False))
            problems = fr.check(root)
            self.assertTrue(any("local directory source" in p for p in problems), problems)

    def test_a_pubspec_lock_package_missing_from_sources_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/generated/sources/pubspec.json"
            sources = json.loads(path.read_text())
            sources[:] = [s for s in sources if "mcp_dart-" not in str(s)]
            path.write_text(json.dumps(sources))
            problems = fr.check(root)
            self.assertTrue(any("mcp_dart 2.4.5" in p for p in problems), problems)

    def test_a_wrong_pubspec_hash_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/generated/sources/pubspec.json"
            sources = json.loads(path.read_text())
            for source in sources:
                if str(source.get("url", "")).endswith("/http-1.6.0.tar.gz"):
                    source["sha256"] = "0" * 64
            path.write_text(json.dumps(sources))
            problems = fr.check(root)
            self.assertTrue(any("http 1.6.0 sha256 differs" in p for p in problems), problems)

    def test_a_missing_generated_output_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            (root / "app/linux/flathub/generated/sources/cargo.json").unlink()
            problems = fr.check(root)
            self.assertTrue(any("cargo.json is missing" in p for p in problems), problems)

    def test_a_header_style_extra_rclone_module_file_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            (root / "app/linux/flathub/rclone-v1.60.0.go.mod.yml").write_text("[]\n")
            problems = fr.check(root)
            self.assertTrue(any("rclone Go source lists" in p for p in problems), problems)

    def test_input_and_generated_app_commit_must_agree(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copy_recipe(root)
            path = root / "app/linux/flathub/com.gigaionllc.airclone.yaml"
            text = path.read_text()
            doc = yaml.safe_load(text)
            app = fr.modules_named(doc)["airclone"]
            source = [s for s in app["sources"]
                      if isinstance(s, dict) and "Airclone" in str(s.get("url"))][0]
            commit = source["commit"]
            self.assertEqual(len(commit), 40)
            path.write_text(text.replace(commit, "0" * 40))
            problems = fr.check(root)
            self.assertTrue(any("Airclone source commit differs" in p
                                for p in problems), problems)


class RenderModules(unittest.TestCase):
    COMMITS = {
        "v1.76.1": "1" * 40,
        "v1.75.2": "2" * 40,
        "v1.74.4": "3" * 40,
        "v1.73.5": "4" * 40,
    }

    def test_all_four_modules_build_program_and_library_in_the_right_place(self):
        versions = list(self.COMMITS)
        text = fr.rclone_modules_text(versions, self.COMMITS)
        modules = yaml.safe_load(text)
        self.assertEqual([m["name"] for m in modules],
                         [f"rclone-{v}" for v in versions])
        current, old = modules[0], modules[1]
        self.assertIn("-o /app/airclone/rclone .", current["build-commands"][1])
        self.assertIn("-o /app/airclone/librclone.so ./librclone",
                      current["build-commands"][2])
        self.assertIn("-o /app/airclone/engines/rclone-v1.75.2 .",
                      old["build-commands"][1])
        self.assertIn("-o /app/airclone/engines/librclone-v1.75.2.so ./librclone",
                      old["build-commands"][2])
        self.assertIn("rm -f /app/airclone/engines/librclone-v1.75.2.h",
                      old["build-commands"][3])
        for module, version in zip(modules, versions):
            self.assertEqual(module["sources"][0]["tag"], version)
            self.assertEqual(module["sources"][0]["commit"], self.COMMITS[version])
            self.assertEqual(module["sources"][1], f"rclone-{version}.go.mod.yml")
            commands = "\n".join(module["build-commands"])
            self.assertEqual(commands.count(f"fs.Version={version}"), 2)

    def test_section_replacement_keeps_the_markers_and_other_modules(self):
        original = (fr.ROOT / "app/linux/flathub/flatpak-flutter.yaml").read_text()
        text = fr.replace_rclone_section(
            original, fr.rclone_modules_text(list(self.COMMITS), self.COMMITS))
        self.assertEqual(text.count(fr.BEGIN), 1)
        self.assertEqual(text.count(fr.END), 1)
        doc = yaml.safe_load(text)
        names = [m["name"] for m in doc["modules"] if isinstance(m, dict)]
        self.assertIn("mpv", names)
        self.assertIn("airclone", names)
        for version in self.COMMITS:
            self.assertIn(f"rclone-{version}", names)

    def test_replacement_needs_one_marked_section(self):
        with self.assertRaises(ValueError):
            fr.replace_rclone_section("modules: []\n", "  - name: x\n")


class SourcePins(unittest.TestCase):
    def test_update_app_source_sets_tag_and_commit(self):
        original = (fr.ROOT / "app/linux/flathub/flatpak-flutter.yaml").read_text()
        text = fr.update_app_source(original, fr.APP_URL, "v1.6.0", "a" * 40)
        doc = yaml.safe_load(text)
        app = fr.modules_named(doc)["airclone"]
        source = [s for s in app["sources"]
                  if isinstance(s, dict) and "Airclone" in str(s.get("url"))][0]
        self.assertEqual(source["tag"], "v1.6.0")
        self.assertEqual(source["commit"], "a" * 40)
        flutter = [s for s in app["sources"]
                   if isinstance(s, dict) and "flutter" in str(s.get("url"))]
        self.assertEqual(len(flutter), 1)

    def test_update_app_source_updates_the_pin_comment(self):
        original = (fr.ROOT / "app/linux/flathub/flatpak-flutter.yaml").read_text()
        text = fr.update_app_source(original, fr.APP_URL, "v1.6.0", "a" * 40)
        self.assertIn(
            "# Airclone source pin: commit " + "a" * 40 + " (the\n"
            "# 1.6.0 code, with all four engines).",
            text,
        )
        doc = yaml.safe_load(original)
        app = fr.modules_named(doc)["airclone"]
        source = [s for s in app["sources"]
                  if isinstance(s, dict) and "Airclone" in str(s.get("url"))][0]
        self.assertNotIn(source["commit"], text)

    def test_update_flutter_source_replaces_the_tag(self):
        original = (fr.ROOT / "app/linux/flathub/flatpak-flutter.yaml").read_text()
        text = fr.update_flutter_source(original, "3.50.1")
        doc = yaml.safe_load(text)
        app = fr.modules_named(doc)["airclone"]
        source = [s for s in app["sources"]
                  if isinstance(s, dict) and "flutter" in str(s.get("url"))][0]
        self.assertEqual(source["tag"], "3.50.1")
        self.assertNotIn("commit", source)

    def test_git_tag_commit_prefers_the_peeled_tag(self):
        def runner(cmd, **kwargs):
            return subprocess.CompletedProcess(
                cmd, 0, stdout=(
                    "1" * 40 + "\trefs/tags/v1.2.3\n"
                    + "2" * 40 + "\trefs/tags/v1.2.3^{}\n"), stderr="")

        self.assertEqual(fr.git_tag_commit(fr.RCLONE_URL, "v1.2.3", runner), "2" * 40)

    def test_git_tag_commit_uses_a_lightweight_tag(self):
        def runner(cmd, **kwargs):
            return subprocess.CompletedProcess(
                cmd, 0, stdout="3" * 40 + "\trefs/tags/v1.2.3\n", stderr="")

        self.assertEqual(fr.git_tag_commit(fr.RCLONE_URL, "v1.2.3", runner), "3" * 40)

    def test_git_tag_commit_refuses_a_missing_tag(self):
        def runner(cmd, **kwargs):
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        with self.assertRaises(ValueError):
            fr.git_tag_commit(fr.RCLONE_URL, "v1.2.3", runner)


if __name__ == "__main__":
    unittest.main()
