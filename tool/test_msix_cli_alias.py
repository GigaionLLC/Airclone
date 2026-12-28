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


def add_cli_alias_extension(root: ET.Element) -> None:
    app = [a for a in m._applications(root) if m._is_application(a)][0]
    extensions = app.find(m.qname(m.NS_FOUNDATION, "Extensions"))
    extension = ET.SubElement(
        extensions,
        m.qname(m.NS_UAP5, "Extension"),
        {
            "Category": "windows.appExecutionAlias",
            "Executable": "airclone-cli.exe",
            "EntryPoint": "Windows.FullTrustApplication",
        },
    )
    alias = ET.SubElement(
        extension,
        m.qname(m.NS_UAP5, "AppExecutionAlias"),
        {m.qname(m.NS_DESKTOP4, "Subsystem"): "console"},
    )
    ET.SubElement(alias, m.qname(m.NS_UAP5, "ExecutionAlias"), {"Alias": "airclone-cli.exe"})
    ignorable = root.get("IgnorableNamespaces", "").split()
    if "uap5" not in ignorable:
        ignorable.append("uap5")
    root.set("IgnorableNamespaces", " ".join(ignorable))


def add_second_application(root: ET.Element, applist_entry: str | None = "none") -> None:
    apps = m._applications(root)
    base = [a for a in apps if m._is_application(a)][0]
    visual = copy.deepcopy(m._visual_elements(base))
    if applist_entry is None:
        visual.attrib.pop("AppListEntry", None)
    else:
        visual.set("AppListEntry", applist_entry)
    cli = ET.Element(
        m.qname(m.NS_FOUNDATION, "Application"),
        {
            "Id": "aircloneCli",
            "Executable": "airclone-cli.exe",
            "EntryPoint": "Windows.FullTrustApplication",
            m.qname(m.NS_DESKTOP4, "Subsystem"): "console",
            m.qname(m.NS_DESKTOP4, "SupportsMultipleInstances"): "true",
        },
    )
    cli.append(visual)
    extensions = ET.SubElement(cli, m.qname(m.NS_FOUNDATION, "Extensions"))
    extension = ET.SubElement(
        extensions,
        m.qname(m.NS_UAP5, "Extension"),
        {
            "Category": "windows.appExecutionAlias",
            "Executable": "airclone-cli.exe",
            "EntryPoint": "Windows.FullTrustApplication",
        },
    )
    alias = ET.SubElement(
        extension,
        m.qname(m.NS_UAP5, "AppExecutionAlias"),
        {m.qname(m.NS_DESKTOP4, "Subsystem"): "console"},
    )
    ET.SubElement(alias, m.qname(m.NS_UAP5, "ExecutionAlias"), {"Alias": "airclone-cli.exe"})
    apps.append(cli)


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

    def test_check_accepts_the_one_application_store_manifest(self):
        code, out = self.run_cli("check", self.manifest)
        self.assertEqual(code, 0, out)
        root = m.parse_manifest(self.manifest)
        self.assertEqual(m.check_manifest(root), [])

    def test_check_refuses_any_applist_entry_none(self):
        root = m.parse_manifest(self.manifest)
        m._visual_elements(
            [a for a in m._applications(root) if m._is_application(a)][0]
        ).set("AppListEntry", "none")
        problems = m.check_manifest(root)
        self.assertTrue(any("AppListEntry" in p for p in problems), problems)

    def test_check_refuses_a_second_application_even_without_none(self):
        root = m.parse_manifest(self.manifest)
        add_second_application(root, applist_entry=None)
        problems = m.check_manifest(root)
        self.assertTrue(any("exactly one Application" in p for p in problems), problems)

        with_none = m.parse_manifest(self.manifest)
        add_second_application(with_none, applist_entry="none")
        problems = m.check_manifest(with_none)
        self.assertTrue(any("AppListEntry" in p for p in problems), problems)
        self.assertTrue(any("exactly one Application" in p for p in problems), problems)

    def test_check_refuses_the_two_extension_workaround(self):
        root = m.parse_manifest(self.manifest)
        add_cli_alias_extension(root)
        problems = m.check_manifest(root)
        self.assertTrue(
            any("allows only one" in p for p in problems), problems
        )
        self.assertTrue(
            any("airclone-cli.exe" in p and "instead of" in p for p in problems),
            problems,
        )
        self.assertTrue(any("cannot be an execution alias" in p for p in problems), problems)

    def test_check_refuses_a_cli_alias_on_the_airclone_extension(self):
        root = m.parse_manifest(self.manifest)
        app = [a for a in m._applications(root) if m._is_application(a)][0]
        extension = m._alias_extensions(app)[0]
        ET.SubElement(
            extension,
            "{http://schemas.microsoft.com/appx/manifest/desktop/windows10}ExecutionAlias",
            {"Alias": "airclone-cli.exe"},
        )
        problems = m.check_manifest(root)
        self.assertTrue(
            any("cannot be an execution alias" in p for p in problems), problems
        )

    def test_check_refuses_a_missing_base_alias(self):
        root = m.parse_manifest(self.manifest)
        app = [a for a in m._applications(root) if m._is_application(a)][0]
        app.find(m.qname(m.NS_FOUNDATION, "Extensions")).remove(
            m._alias_extensions(app)[0]
        )
        problems = m.check_manifest(root)
        self.assertTrue(any("no windows.appExecutionAlias" in p for p in problems), problems)
        self.assertTrue(any("airclone.exe" in p for p in problems), problems)

    def test_check_refuses_a_wrong_executable_application(self):
        root = m.parse_manifest(self.manifest)
        app = [a for a in m._applications(root) if m._is_application(a)][0]
        app.set("Executable", "other.exe")
        problems = m.check_manifest(root)
        self.assertTrue(any("airclone.exe" in p for p in problems), problems)

    def test_bad_usage_is_exit_2(self):
        self.assertEqual(self.run_cli()[0], 2)
        self.assertEqual(self.run_cli("add", self.manifest)[0], 2)
        self.assertEqual(self.run_cli("check")[0], 2)


class PackageTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        self.baseline = os.path.join(self.dir, "baseline.msix")
        self.candidate = os.path.join(self.dir, "candidate.msix")
        self.root = ET.fromstring(BASE_MANIFEST)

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

    def test_verify_accepts_same_files_and_manifest(self):
        files = {"airclone.exe": b"app", "airclone-cli.exe": b"cli", "Images/logo.png": b"png"}
        self.write_package(self.baseline, self._xml(self.root), files)
        self.write_package(self.candidate, self._xml(self.root), files)
        self.assertEqual(m.verify_packages(self.baseline, self.candidate), [])

    def test_verify_catches_a_missing_or_extra_file(self):
        files = {"airclone.exe": b"app", "airclone-cli.exe": b"cli"}
        self.write_package(self.baseline, self._xml(self.root), files)
        self.write_package(
            self.candidate,
            self._xml(self.root),
            {"airclone.exe": b"app"},
        )
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("missing" in p for p in problems), problems)
        self.write_package(
            self.candidate,
            self._xml(self.root),
            {**files, "extra.txt": b"x"},
        )
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("extra" in p for p in problems), problems)

    def test_verify_catches_any_manifest_change(self):
        files = {"airclone.exe": b"app"}
        changed = copy.deepcopy(self.root)
        changed.find(m.qname(m.NS_FOUNDATION, "Properties")).find(
            m.qname(m.NS_FOUNDATION, "Description")
        ).text = "Something else"
        self.write_package(self.baseline, self._xml(self.root), files)
        self.write_package(self.candidate, self._xml(changed), files)
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("differs" in p for p in problems), problems)

    def test_verify_rejects_a_baseline_with_a_headless_second_application(self):
        files = {"airclone-cli.exe": b"cli"}
        headless = copy.deepcopy(self.root)
        add_second_application(headless, applist_entry="none")
        self.write_package(self.baseline, self._xml(headless), files)
        self.write_package(self.candidate, self._xml(headless), files)
        problems = m.verify_packages(self.baseline, self.candidate)
        self.assertTrue(any("AppListEntry" in p for p in problems), problems)
        self.assertTrue(any("exactly one Application" in p for p in problems), problems)


class Workflows(unittest.TestCase):
    def test_release_checks_the_store_manifest_without_adding_an_application(self):
        text = read(os.path.join(HERE, "..", ".github", "workflows", "release.yml"))
        self.assertIn("dart run msix:build", text)
        self.assertIn("msix_cli_alias.py check", text)
        self.assertIn("dart run msix:pack", text)
        self.assertNotIn("dart run msix:create", text)
        self.assertNotIn("msix_cli_alias.py add", text)
        self.assertIn("release_cli.py airclone.msix", text)
        self.assertIn("release_engine.py airclone.msix", text)

    def test_msix_alias_workflow_proves_the_store_manifest_and_payload(self):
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
        self.assertNotIn("msix_cli_alias.py add", text)
        self.assertIn("dart run msix:create", text)
        self.assertIn("dart run msix:build", text)
        self.assertIn("msix_cli_alias.py check", text)
        self.assertIn("dart run msix:pack", text)
        self.assertIn("msix_cli_alias.py verify", text)
        self.assertIn("Add-AppxPackage -Register", text)
        self.assertIn("airclone-cli.exe", text)
        self.assertIn("airclone-cli.exe places", text)


if __name__ == "__main__":
    unittest.main()
