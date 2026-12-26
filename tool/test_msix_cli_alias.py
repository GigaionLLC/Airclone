#!/usr/bin/env python3
"""Tests for tool/msix_cli_alias.py.

Run from the repo root: python tool/test_msix_cli_alias.py
"""
from __future__ import annotations

import contextlib
import copy
import io
import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import msix_cli_alias as m  # noqa: E402


def read(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        return f.read()

BASE_MANIFEST = """<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
         xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
         xmlns:uap3="http://schemas.microsoft.com/appx/manifest/uap/windows10/3"
         xmlns:desktop="http://schemas.microsoft.com/appx/manifest/desktop/windows10"
         xmlns:desktop4="http://schemas.microsoft.com/appx/manifest/desktop/windows10/4"
         IgnorableNamespaces="uap3 desktop">
  <Identity Name="Airclone.AliasTest" Version="1.0.0.0" Publisher="CN=Test" ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>Airclone</DisplayName>
    <PublisherDisplayName>Test</PublisherDisplayName>
    <Logo>Images\\StoreLogo.png</Logo>
    <Description>Airclone</Description>
  </Properties>
  <Applications>
    <Application Id="airclone" Executable="airclone.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements BackgroundColor="transparent" DisplayName="Airclone" Description="Airclone"
        Square150x150Logo="Images\\Square150x150Logo.png" Square44x44Logo="Images\\Square44x44Logo.png">
        <uap:DefaultTile ShortName="Airclone" Square310x310Logo="Images\\LargeTile.png"
          Square71x71Logo="Images\\SmallTile.png" Wide310x150Logo="Images\\Wide310x150Logo.png">
          <uap:ShowNameOnTiles><uap:ShowOn Tile="square150x150Logo" /></uap:ShowNameOnTiles>
        </uap:DefaultTile>
        <uap:SplashScreen Image="Images\\SplashScreen.png" />
        <uap:LockScreen BadgeLogo="Images\\BadgeLogo.png" Notification="badge" />
      </uap:VisualElements>
      <Extensions>
        <uap3:Extension Category="windows.appExecutionAlias" Executable="airclone.exe" EntryPoint="Windows.FullTrustApplication">
          <uap3:AppExecutionAlias>
            <desktop:ExecutionAlias Alias="airclone.exe" />
          </uap3:AppExecutionAlias>
        </uap3:Extension>
      </Extensions>
    </Application>
  </Applications>
</Package>
"""


class ManifestTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        self.manifest = os.path.join(self.dir, "AppxManifest.xml")
        with open(self.manifest, "w", encoding="utf-8") as f:
            f.write(BASE_MANIFEST)

    def run_cli(self, *argv: str) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = m.main(list(argv))
        return code, out.getvalue()

    def test_add_writes_the_second_application_and_alias(self):
        code, out = self.run_cli("add", self.manifest)
        self.assertEqual(code, 0, out)
        root = m.parse_manifest(self.manifest)
        self.assertEqual(m.check_cli_alias(root), [])
        self.assertTrue(m._has_base_alias(root))
        apps = [a for a in m._applications(root) if m._is_application(a)]
        self.assertEqual(len(apps), 2)
        cli = [a for a in apps if a.get("Executable") == "airclone-cli.exe"][0]
        self.assertEqual(cli.get("Id"), "aircloneCli")
        self.assertEqual(
            cli.get(m.qname(m.NS_DESKTOP4, "Subsystem")), "console"
        )
        visual = m._visual_elements(cli)
        self.assertEqual(visual.get("AppListEntry"), "none")
        self.assertEqual(
            cli.find(".//" + m.qname(m.NS_UAP5, "ExecutionAlias")).get("Alias"),
            "airclone-cli.exe",
        )
        self.assertIn("uap5", root.get("IgnorableNamespaces", "").split())

    def test_add_is_idempotent(self):
        self.assertEqual(self.run_cli("add", self.manifest)[0], 0)
        first = m.canonical(m.parse_manifest(self.manifest))
        self.assertEqual(self.run_cli("add", self.manifest)[0], 0)
        second = m.canonical(m.parse_manifest(self.manifest))
        self.assertEqual(first, second)

    def test_check_rejects_broken_variants(self):
        self.assertEqual(self.run_cli("add", self.manifest)[0], 0)
        good = m.parse_manifest(self.manifest)
        self.assertEqual(m.check_cli_alias(good), [])

        missing = copy.deepcopy(good)
        cli = [
            a
            for a in m._applications(missing)
            if m._is_application(a) and a.get("Executable") == "airclone-cli.exe"
        ][0]
        m._applications(missing).remove(cli)
        self.assertTrue(m.check_cli_alias(missing))

        no_none = copy.deepcopy(good)
        cli = [
            a
            for a in m._applications(no_none)
            if m._is_application(a) and a.get("Executable") == "airclone-cli.exe"
        ][0]
        m._visual_elements(cli).attrib.pop("AppListEntry")
        self.assertTrue(m.check_cli_alias(no_none))

        no_console = copy.deepcopy(good)
        cli = [
            a
            for a in m._applications(no_console)
            if m._is_application(a) and a.get("Executable") == "airclone-cli.exe"
        ][0]
        cli.attrib.pop(m.qname(m.NS_DESKTOP4, "Subsystem"))
        self.assertTrue(m.check_cli_alias(no_console))

    def test_add_rejects_a_manifest_without_the_airclone_application(self):
        with open(self.manifest, "w", encoding="utf-8") as f:
            f.write(BASE_MANIFEST.replace('Executable="airclone.exe"', 'Executable="other.exe"', 1))
        code, out = self.run_cli("add", self.manifest)
        self.assertEqual(code, 1)
        self.assertIn("airclone.exe", out)

    def test_bad_usage_is_exit_2(self):
        self.assertEqual(self.run_cli()[0], 2)
        self.assertEqual(self.run_cli("add")[0], 2)


class PackageTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        self.baseline = os.path.join(self.dir, "baseline.msix")
        self.candidate = os.path.join(self.dir, "candidate.msix")
        with tempfile.NamedTemporaryFile(
            "w", suffix=".xml", delete=False, encoding="utf-8"
        ) as f:
            self.xml = f.name
            f.write(BASE_MANIFEST)
        self.addCleanup(lambda: os.unlink(self.xml))
        self.base_root = m.parse_manifest(self.xml)
        self.cand_root = m.add_alias_to_root(copy.deepcopy(self.base_root))

    def write_package(self, path: str, manifest: str, files: dict[str, bytes]):
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("AppxManifest.xml", manifest)
            for name, data in files.items():
                z.writestr(name, data)

    def _xml(self, root) -> str:
        tree = ET.ElementTree(root)
        out = io.BytesIO()
        tree.write(out, encoding="utf-8", xml_declaration=True)
        return out.getvalue().decode("utf-8")

    def test_verify_accepts_same_files_and_expected_manifest_change(self):
        files = {"airclone.exe": b"app", "Images/logo.png": b"png"}
        self.write_package(
            self.baseline, self._xml(self.base_root), files
        )
        self.write_package(
            self.candidate, self._xml(self.cand_root), files
        )
        self.assertEqual(m.verify_packages(self.baseline, self.candidate), [])

    def test_verify_catches_a_missing_or_extra_file(self):
        files = {"airclone.exe": b"app", "airclone-cli.exe": b"cli"}
        self.write_package(self.baseline, self._xml(self.base_root), files)
        self.write_package(
            self.candidate,
            self._xml(self.cand_root),
            {"airclone.exe": b"app"},
        )
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("missing" in p for p in problems), problems)
        self.write_package(
            self.candidate,
            self._xml(self.cand_root),
            {**files, "extra.txt": b"x"},
        )
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("extra" in p for p in problems), problems)

    def test_verify_catches_any_other_manifest_change(self):
        files = {"airclone.exe": b"app"}
        changed = copy.deepcopy(self.cand_root)
        changed.find(m.qname(m.NS_FOUNDATION, "Properties")).find(
            m.qname(m.NS_FOUNDATION, "Description")
        ).text = "Something else"
        self.write_package(self.baseline, self._xml(self.base_root), files)
        self.write_package(self.candidate, self._xml(changed), files)
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("differs" in p for p in problems), problems)

    def test_verify_rejects_a_baseline_that_already_has_the_cli(self):
        files = {"airclone-cli.exe": b"cli"}
        self.write_package(self.baseline, self._xml(self.cand_root), files)
        self.write_package(self.candidate, self._xml(self.cand_root), files)
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("already" in p for p in problems), problems)


class Workflows(unittest.TestCase):
    def test_release_uses_build_edit_pack_not_create(self):
        text = read(os.path.join(HERE, "..", ".github", "workflows", "release.yml"))
        self.assertIn("dart run msix:build", text)
        self.assertIn("msix_cli_alias.py add", text)
        self.assertIn("msix_cli_alias.py check", text)
        self.assertIn("dart run msix:pack", text)
        self.assertNotIn("dart run msix:create", text)

    def test_msix_alias_workflow_proves_both_packages(self):
        text = read(
            os.path.join(HERE, "..", ".github", "workflows", "msix-alias.yml")
        )
        self.assertIn("workflow_dispatch:", text)
        self.assertIn("branches: [main]", text)
        self.assertNotIn("lane/airclone-14-wire", text)
        self.assertIn("      - 'tool/msix_cli_alias.py'", text)
        self.assertIn("      - 'app/windows/**'", text)
        self.assertIn("      - '.github/workflows/msix-alias.yml'", text)
        self.assertNotIn("packages/airclone_wire", text)
        self.assertIn("permissions:\n  contents: read", text)
        self.assertNotIn("secrets.", text)
        self.assertNotIn("Get-Process -Name", text)
        self.assertIn("dart run msix:create", text)
        self.assertIn("dart run msix:build", text)
        self.assertIn("msix_cli_alias.py add", text)
        self.assertIn("dart run msix:pack", text)
        self.assertIn("msix_cli_alias.py verify", text)
        self.assertIn("Add-AppxPackage -Register", text)
        self.assertIn("airclone-cli.exe --help", text)
        self.assertIn("airclone-cli.exe places", text)


if __name__ == "__main__":
    unittest.main()
