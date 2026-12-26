#!/usr/bin/env python3
"""Add and check the console program's app execution alias in AppxManifest.xml.

    python tool/msix_cli_alias.py add <AppxManifest.xml>
    python tool/msix_cli_alias.py check <AppxManifest.xml>
    python tool/msix_cli_alias.py verify <baseline.msix> <candidate.msix>

The msix tool (3.18.0) writes one Application with one app execution alias,
`airclone.exe`. The Store package also needs `airclone-cli.exe` as a console
program. `add` adds a second Application with AppListEntry="none" (so Start
shows only Airclone), desktop4:Subsystem="console" and a uap5 app execution
alias, leaving the first Application untouched.

`verify` checks that a package built by msix:build + add + msix:pack has the
same file list as one made by msix:create --store, and that its manifest is
exactly the baseline manifest with this one addition.

Exit code: 0 = good, 1 = check failed, 2 = bad usage. ASCII output only.
"""
from __future__ import annotations

import copy
import sys
import zipfile
import xml.etree.ElementTree as ET

NS_FOUNDATION = "http://schemas.microsoft.com/appx/manifest/foundation/windows10"
NS_UAP = "http://schemas.microsoft.com/appx/manifest/uap/windows10"
NS_UAP3 = "http://schemas.microsoft.com/appx/manifest/uap/windows10/3"
NS_UAP5 = "http://schemas.microsoft.com/appx/manifest/uap/windows10/5"
NS_DESKTOP = "http://schemas.microsoft.com/appx/manifest/desktop/windows10"
NS_DESKTOP4 = "http://schemas.microsoft.com/appx/manifest/desktop/windows10/4"

CLI_APP_ID = "aircloneCli"
CLI_EXE = "airclone-cli.exe"
CLI_ALIAS = "airclone-cli.exe"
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
        if child.tag == qname(NS_UAP, "VisualElements"):
            return child
    return None


def _has_base_alias(root: ET.Element) -> bool:
    apps = _applications(root)
    for app in apps:
        if not _is_application(app) or app.get("Executable") != BASE_EXE:
            continue
        for ext in app.iter():
            if ext.tag == qname(NS_UAP3, "Extension") and ext.get(
                "Category"
            ) == "windows.appExecutionAlias":
                for alias in ext.iter():
                    if alias.get("Alias") == BASE_ALIAS:
                        return True
    return False


def add_alias_to_root(root: ET.Element) -> ET.Element:
    """Mutate [root] by adding the airclone-cli Application; returns [root]."""
    if _local(root.tag) != "Package":
        raise ValueError("not an AppxManifest Package")
    apps = _applications(root)

    base = None
    for app in list(apps):
        if not _is_application(app):
            continue
        if app.get("Id") == CLI_APP_ID or app.get("Executable") == CLI_EXE:
            apps.remove(app)
            continue
        if base is None and app.get("Executable") == BASE_EXE:
            base = app
    if base is None:
        raise ValueError(f"no Application with Executable={BASE_EXE}")

    visual = _visual_elements(base)
    if visual is None:
        raise ValueError("first Application has no uap:VisualElements")
    cli_visual = copy.deepcopy(visual)
    cli_visual.set("AppListEntry", "none")

    cli_app = ET.Element(
        qname(NS_FOUNDATION, "Application"),
        {
            "Id": CLI_APP_ID,
            "Executable": CLI_EXE,
            "EntryPoint": "Windows.FullTrustApplication",
            qname(NS_DESKTOP4, "Subsystem"): "console",
            qname(NS_DESKTOP4, "SupportsMultipleInstances"): "true",
        },
    )
    cli_app.append(cli_visual)
    extensions = ET.SubElement(cli_app, qname(NS_FOUNDATION, "Extensions"))
    extension = ET.SubElement(
        extensions,
        qname(NS_UAP5, "Extension"),
        {
            "Category": "windows.appExecutionAlias",
            "Executable": CLI_EXE,
            "EntryPoint": "Windows.FullTrustApplication",
        },
    )
    alias = ET.SubElement(
        extension,
        qname(NS_UAP5, "AppExecutionAlias"),
        {qname(NS_DESKTOP4, "Subsystem"): "console"},
    )
    ET.SubElement(alias, qname(NS_UAP5, "ExecutionAlias"), {"Alias": CLI_ALIAS})
    apps.append(cli_app)

    ignorable = root.get("IgnorableNamespaces", "").split()
    if "uap5" not in ignorable:
        ignorable.append("uap5")
    root.set("IgnorableNamespaces", " ".join(ignorable).strip())
    return root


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


def check_cli_alias(root: ET.Element) -> list[str]:
    problems: list[str] = []
    if not _has_base_alias(root):
        problems.append("the original airclone.exe execution alias is missing")
    apps = _applications(root)
    cli_apps = [
        app
        for app in apps
        if _is_application(app) and app.get("Executable") == CLI_EXE
    ]
    if len(cli_apps) != 1:
        return problems + [
            f"expected one {CLI_EXE} Application, found {len(cli_apps)}"
        ]
    app = cli_apps[0]
    if app.get("Id") != CLI_APP_ID:
        problems.append(f"{CLI_EXE} Application Id is {app.get('Id')!r}")
    if app.get("EntryPoint") != "Windows.FullTrustApplication":
        problems.append("cli Application EntryPoint is not FullTrustApplication")
    if app.get(qname(NS_DESKTOP4, "Subsystem")) != "console":
        problems.append("cli Application lacks desktop4:Subsystem=console")
    if app.get(qname(NS_DESKTOP4, "SupportsMultipleInstances")) != "true":
        problems.append(
            "cli Application lacks desktop4:SupportsMultipleInstances=true"
        )
    visual = _visual_elements(app)
    if visual is None:
        problems.append("cli Application has no VisualElements")
    elif visual.get("AppListEntry") != "none":
        problems.append('cli VisualElements lacks AppListEntry="none"')

    aliases: list[tuple[ET.Element, ET.Element | None, ET.Element | None]] = []
    for extension in app.iter(qname(NS_UAP5, "Extension")):
        if extension.get("Category") != "windows.appExecutionAlias":
            continue
        if extension.get("Executable") != CLI_EXE:
            problems.append("cli execution alias points at the wrong executable")
        alias_group = extension.find(qname(NS_UAP5, "AppExecutionAlias"))
        if alias_group is None:
            problems.append("cli extension has no uap5:AppExecutionAlias")
            continue
        if alias_group.get(qname(NS_DESKTOP4, "Subsystem")) != "console":
            problems.append("uap5:AppExecutionAlias lacks Subsystem=console")
        execution = alias_group.find(qname(NS_UAP5, "ExecutionAlias"))
        if execution is None or execution.get("Alias") != CLI_ALIAS:
            problems.append("uap5:ExecutionAlias is missing airclone-cli.exe")
        aliases.append((extension, alias_group, execution))
    if len(aliases) != 1:
        problems.append(
            f"expected one uap5 app execution alias for {CLI_EXE}, found {len(aliases)}"
        )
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

    if any(
        _is_application(app) and app.get("Executable") == CLI_EXE
        for app in _applications(base_root)
    ):
        problems.append("baseline package already has airclone-cli.exe")
    expected = add_alias_to_root(copy.deepcopy(base_root))
    if canonical(cand_root) != canonical(expected):
        problems.append(
            "candidate manifest differs from the baseline beyond the added alias"
        )
    problems.extend(check_cli_alias(cand_root))
    return problems


def main(argv: list[str]) -> int:
    if len(argv) == 2 and argv[0] == "add":
        try:
            root = read_manifest(argv[1])
            add_alias_to_root(root)
            write_manifest(root, argv[1])
        except (OSError, ET.ParseError, ValueError) as exc:
            print(f"::error::msix_cli_alias.py add failed: {exc}")
            return 1
        print(f"  alias    {argv[1]} has {CLI_ALIAS}")
        return 0
    if len(argv) == 2 and argv[0] == "check":
        try:
            problems = check_cli_alias(read_manifest(argv[1]))
        except (OSError, ET.ParseError, ValueError) as exc:
            print(f"::error::msix_cli_alias.py check failed: {exc}")
            return 1
        for problem in problems:
            print(f"::error::{argv[1]}: {problem}")
        if not problems:
            print(f"  alias    {argv[1]} is good")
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
                f"  packages {argv[1]} and {argv[2]} have the same file list; "
                "the manifest differs only by the console alias"
            )
        return 1 if problems else 0
    print(
        "Usage: msix_cli_alias.py add <AppxManifest.xml> | "
        "check <AppxManifest.xml> | verify <baseline.msix> <candidate.msix>",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
