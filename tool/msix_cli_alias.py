#!/usr/bin/env python3
"""Check the Microsoft Store package's AppxManifest.xml.

    python tool/msix_cli_alias.py check <AppxManifest.xml>
    python tool/msix_cli_alias.py verify <baseline.msix> <candidate.msix>

The Microsoft Store refuses a package that declares a headless app: an
Application whose uap:VisualElements has AppListEntry="none" (or a second
Application that has no Start menu entry). Windows also refuses more than one
windows.appExecutionAlias Extension on one Application (0x80080204 on current
Windows 11: "Only one Extension element with Category attribute value
'windows.appExecutionAlias' may be declared").

Airclone's Store package therefore keeps the single Application written by the
msix tool with its existing airclone.exe execution alias (the Store version's
scheduled tasks start it). airclone-cli.exe stays in the package as a file but
has no execution alias: one Extension has one Executable attribute, and a
second Extension on the same Application is refused by Windows.

`check` refuses AppListEntry="none", any second Application, more than one
appExecutionAlias Extension on an Application, an alias Extension that runs
another program, and a missing airclone.exe alias.
`verify` checks that a package built by msix:build + msix:pack has the same
file list and AppxManifest.xml as one made by msix:create --store, and that the
manifest passes `check`. The file list check proves airclone-cli.exe and the
rclone engine are still inside the package.

Exit code: 0 = good, 1 = check failed, 2 = bad usage. ASCII output only.
"""
from __future__ import annotations

import sys
import zipfile
import xml.etree.ElementTree as ET

NS_FOUNDATION = "http://schemas.microsoft.com/appx/manifest/foundation/windows10"
NS_UAP = "http://schemas.microsoft.com/appx/manifest/uap/windows10"
NS_UAP3 = "http://schemas.microsoft.com/appx/manifest/uap/windows10/3"
NS_UAP5 = "http://schemas.microsoft.com/appx/manifest/uap/windows10/5"
NS_DESKTOP = "http://schemas.microsoft.com/appx/manifest/desktop/windows10"
NS_DESKTOP4 = "http://schemas.microsoft.com/appx/manifest/desktop/windows10/4"

CLI_EXE = "airclone-cli.exe"
BASE_EXE = "airclone.exe"
BASE_ALIAS = "airclone.exe"

PREFIXES = {
    NS_FOUNDATION: "",
    NS_UAP: "uap",
    NS_UAP3: "uap3",
    NS_UAP5: "uap5",
    NS_DESKTOP: "desktop",
    NS_DESKTOP4: "desktop4",
}


def qname(namespace: str, name: str) -> str:
    return f"{{{namespace}}}{name}"


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def _applications(root: ET.Element) -> ET.Element:
    for child in root:
        if _local(child.tag) == "Applications":
            return child
    raise ValueError("AppxManifest.xml has no Applications element")


def _is_application(element: ET.Element) -> bool:
    return _local(element.tag) == "Application"


def _visual_elements(app: ET.Element) -> ET.Element | None:
    for child in app:
        if _local(child.tag) == "VisualElements":
            return child
    return None


def _alias_extensions(app: ET.Element) -> list[ET.Element]:
    """Every windows.appExecutionAlias Extension of [app], whatever namespace."""
    return [
        element
        for element in app.iter()
        if _local(element.tag) == "Extension"
        and element.get("Category") == "windows.appExecutionAlias"
    ]


def _has_base_alias(root: ET.Element) -> bool:
    apps = _applications(root)
    for app in apps:
        if not _is_application(app) or app.get("Executable") != BASE_EXE:
            continue
        for ext in _alias_extensions(app):
            for alias in ext.iter():
                if (
                    _local(alias.tag) == "ExecutionAlias"
                    and alias.get("Alias") == BASE_ALIAS
                ):
                    return True
    return False


def check_manifest(root: ET.Element) -> list[str]:
    """What the Store or current Windows would refuse in [root]."""
    problems: list[str] = []
    if _local(root.tag) != "Package":
        return ["AppxManifest.xml root is not Package"]

    apps = _applications(root)
    applications = [app for app in apps if _is_application(app)]

    for element in root.iter():
        value = element.get("AppListEntry")
        if value is not None and value.strip().lower() == "none":
            problems.append(
                'AppListEntry="none" is refused by the Microsoft Store '
                "(headless app)"
            )
            break

    if len(applications) != 1:
        problems.append(
            f"expected exactly one Application, found {len(applications)}"
        )
    if not applications:
        return problems

    for app in applications:
        app_id = app.get("Id") or app.get("Executable") or "?"
        if _visual_elements(app) is None:
            problems.append(f"Application {app_id!r} has no uap:VisualElements")
        extensions = _alias_extensions(app)
        if len(extensions) > 1:
            problems.append(
                f"Application {app_id!r} declares {len(extensions)} "
                "windows.appExecutionAlias Extensions; Windows allows only one"
            )
        for extension in extensions:
            executable = extension.get("Executable") or app.get("Executable")
            if executable != BASE_EXE:
                problems.append(
                    f"Application {app_id!r} has an execution alias Extension "
                    f"running {executable!r} instead of {BASE_EXE}"
                )
            for alias in extension.iter():
                if _local(alias.tag) != "ExecutionAlias":
                    continue
                name = alias.get("Alias")
                if name == CLI_EXE:
                    problems.append(
                        f"{CLI_EXE} cannot be an execution alias in the Store "
                        "package (it would be a second application or run "
                        f"{BASE_EXE})"
                    )
        if not extensions:
            problems.append(
                f"Application {app_id!r} has no windows.appExecutionAlias "
                "Extension"
            )

    if not _has_base_alias(root):
        problems.append("the original airclone.exe execution alias is missing")
    return problems


def canonical(element: ET.Element) -> tuple:
    text = (element.text or "").strip()
    return (
        element.tag,
        tuple(sorted(element.attrib.items())),
        text or None,
        tuple(
            canonical(child)
            for child in element
            if isinstance(child.tag, str)
        ),
    )


def verify_packages(baseline_path: str, candidate_path: str) -> list[str]:
    problems: list[str] = []
    with zipfile.ZipFile(baseline_path) as baseline, zipfile.ZipFile(
        candidate_path
    ) as candidate:
        base_names = baseline.namelist()
        cand_names = candidate.namelist()
        if sorted(base_names) != sorted(cand_names):
            missing = sorted(set(base_names) - set(cand_names))
            extra = sorted(set(cand_names) - set(base_names))
            if missing:
                problems.append(f"candidate is missing files: {missing}")
            if extra:
                problems.append(f"candidate has extra files: {extra}")
        try:
            base_root = ET.fromstring(baseline.read("AppxManifest.xml"))
            cand_root = ET.fromstring(candidate.read("AppxManifest.xml"))
        except KeyError as exc:
            return problems + [f"no AppxManifest.xml in package: {exc}"]
        except ET.ParseError as exc:
            return problems + [f"AppxManifest.xml cannot be parsed: {exc}"]

    if canonical(cand_root) != canonical(base_root):
        problems.append("candidate manifest differs from the baseline")
    problems.extend(check_manifest(cand_root))
    return problems


def parse_manifest(path: str) -> ET.Element:
    return ET.parse(path).getroot()


def read_manifest(path: str) -> ET.Element:
    return parse_manifest(path)


def write_manifest(root: ET.Element, path: str) -> None:
    for namespace, prefix in PREFIXES.items():
        ET.register_namespace(prefix, namespace)
    tree = ET.ElementTree(root)
    ET.indent(tree, space="  ")
    tree.write(path, encoding="utf-8", xml_declaration=True)


def main(argv: list[str]) -> int:
    if len(argv) == 2 and argv[0] == "check":
        try:
            problems = check_manifest(read_manifest(argv[1]))
        except (OSError, ET.ParseError, ValueError) as exc:
            print(f"::error::msix_cli_alias.py check failed: {exc}")
            return 1
        for problem in problems:
            print(f"::error::{argv[1]}: {problem}")
        if not problems:
            print(f"  manifest {argv[1]} is good")
        return 1 if problems else 0
    if len(argv) == 3 and argv[0] == "verify":
        try:
            problems = verify_packages(argv[1], argv[2])
        except (OSError, zipfile.BadZipFile, ValueError) as exc:
            print(f"::error::msix_cli_alias.py verify failed: {exc}")
            return 1
        for problem in problems:
            print(f"::error::{argv[2]}: {problem}")
        if not problems:
            print(
                f"  packages {argv[1]} and {argv[2]} have the same file list "
                "and manifest; the Store manifest is valid"
            )
        return 1 if problems else 0
    print(
        "Usage: msix_cli_alias.py check <AppxManifest.xml> | "
        "verify <baseline.msix> <candidate.msix>",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
