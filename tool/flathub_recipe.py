#!/usr/bin/env python3
"""Check and renew Airclone's own source Flatpak recipe.

The recipe lives in app/linux/flathub/: flatpak-flutter.yaml is the human
input, com.gigaionllc.airclone.yaml and generated/ are its offline output, and
each pinned rclone version has a generated Go module source list. It is
separate from the direct-download Flatpak in app/linux/packaging/.

    python3 tool/flathub_recipe.py check
        Cheap check (no network, no build): the manifest and the generated
        offline lists agree with dev/rclone-versions.json and app/pubspec.lock
        (plus packages/airclone_wire/pubspec.lock), all four rclone versions are
        built as program and in-process from their tags, and no build step asks
        for network or a local directory.

    python3 tool/flathub_recipe.py renew --app-tag vX.Y.Z
        For a new version: update the Airclone source pin, regenerate the Go
        module source lists for the pins in dev/rclone-versions.json, update the
        Flutter tag, and run flatpak-flutter to renew generated/ and the
        generated manifest. Needs git, Go, flatpak-go-mod and flatpak-flutter
        (FLATPAK_GO_MOD / FLATPAK_FLUTTER may point at them).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
RECIPE = ROOT / "app/linux/flathub"
APP_ID = "com.gigaionllc.airclone"
APP_URL = "https://github.com/GigaionLLC/Airclone.git"
RCLONE_URL = "https://github.com/rclone/rclone.git"
FLUTTER_URL = "https://github.com/flutter/flutter.git"
FULL_SHA = re.compile(r"^[0-9a-f]{40}$")
SHA256 = re.compile(r"^[0-9a-f]{64}$")
PUB_URL = "https://pub.dev/api/archives/"
PUB_DEST = ".pub-cache/hosted/pub.dev/"
PUB_HASH_DEST = ".pub-cache/hosted-hashes/pub.dev"
BEGIN = "# BEGIN rclone engines"
END = "# END rclone engines"


def load_yaml(path: Path):
    with open(path, encoding="utf-8") as f:
        return yaml.safe_load(f)


def load_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def pinned_versions(root: Path = ROOT) -> list[str]:
    data = load_json(root / "dev/rclone-versions.json")
    return [data["current"]["version"], *[v["version"] for v in data["older"]]]


def modules_named(doc: dict) -> dict[str, dict]:
    return {
        m["name"]: m
        for m in doc.get("modules", [])
        if isinstance(m, dict) and "name" in m
    }


def iter_modules(modules):
    for module in modules:
        if isinstance(module, dict) and "name" in module:
            yield module
            yield from iter_modules(module.get("modules", []))


def check(root: Path = ROOT) -> list[str]:
    """Return every rule broken by the recipe under [root] (empty is good)."""
    problems: list[str] = []
    recipe = root / "app/linux/flathub"
    input_path = recipe / "flatpak-flutter.yaml"
    manifest_path = recipe / "com.gigaionllc.airclone.yaml"
    foreign_path = recipe / "foreign.json"
    gen = recipe / "generated"

    for path in (input_path, manifest_path, foreign_path,
                 root / "dev/rclone-versions.json",
                 root / "app/pubspec.lock",
                 root / "packages/airclone_wire/pubspec.lock"):
        if not path.is_file():
            problems.append(f"{path.relative_to(root) if root in path.parents else path} is missing")
    if problems:
        return problems

    try:
        inp = load_yaml(input_path)
        man = load_yaml(manifest_path)
    except yaml.YAMLError as exc:
        return [f"YAML does not parse: {exc}"]

    # Manifest basics, including the marker that keeps a store build from
    # downloading or self-updating.
    if man.get("id") != APP_ID and man.get("app-id") != APP_ID:
        problems.append("manifest id/app-id is not com.gigaionllc.airclone")
    if man.get("runtime") != "org.freedesktop.Platform":
        problems.append("manifest runtime is not org.freedesktop.Platform")
    if str(man.get("runtime-version")) != "26.08":
        problems.append("manifest runtime-version is not 26.08")
    if man.get("sdk") != "org.freedesktop.Sdk":
        problems.append("manifest sdk is not org.freedesktop.Sdk")
    exts = man.get("sdk-extensions", [])
    for ext in ("org.freedesktop.Sdk.Extension.llvm22",
                "org.freedesktop.Sdk.Extension.golang"):
        if ext not in exts:
            problems.append(f"manifest lacks sdk extension {ext}")
    if man.get("command") != "airclone":
        problems.append("manifest command is not airclone")
    args = man.get("finish-args", [])
    if "--env=AIRCLONE_INSTALL_CHANNEL=flathub" not in args:
        problems.append("finish-args lacks AIRCLONE_INSTALL_CHANNEL=flathub")
    if "--filesystem=host" not in args:
        problems.append("finish-args lacks --filesystem=host")

    header = manifest_path.read_text(encoding="utf-8")
    top = "\n".join(header.splitlines()[:8])
    if "Generated by flatpak-flutter" not in top or not header.startswith("# DO NOT EDIT."):
        problems.append("com.gigaionllc.airclone.yaml is not marked generated")
    if "Source: flatpak-flutter.yaml" not in top:
        problems.append("generated manifest does not name flatpak-flutter.yaml")

    # No network or local files during the build, and no binary repackaging.
    for label, doc in (("input", inp), ("manifest", man)):
        for module in iter_modules(doc.get("modules", [])):
            opts = module.get("build-options", {}) or {}
            build_args = opts.get("build-args", []) or []
            if any("--share=network" in str(a) for a in build_args):
                problems.append(f"{label} module {module['name']} enables network in build")
            for source in module.get("sources", []) or []:
                if isinstance(source, str):
                    continue
                if source.get("type") == "dir":
                    problems.append(f"{label} module {module['name']} uses a local directory source")
                url = str(source.get("url", ""))
                if url.startswith("file:") or url.startswith("/"):
                    problems.append(f"{label} module {module['name']} has local source {url}")
            commands = "\n".join(module.get("build-commands", []) or [])
            if "pip" in commands and "--share=network" in str(build_args):
                problems.append(f"{label} module {module['name']} runs network pip")

    # The rclone pins: module names, tags, vendored Go sources, and both kinds
    # of engine for every version.
    versions = pinned_versions(root)
    if len(versions) != 4 or len(set(versions)) != 4:
        problems.append(f"dev/rclone-versions.json does not pin four versions: {versions}")
    expected_rclone = {f"rclone-{v}" for v in versions}
    inp_mods = modules_named(inp)
    man_mods = modules_named(man)
    for label, mods in (("input", inp_mods), ("manifest", man_mods)):
        actual = {n for n in mods if n.startswith("rclone-")}
        missing = expected_rclone - actual
        extra = actual - expected_rclone
        if missing:
            problems.append(f"{label} lacks rclone modules: {sorted(missing)}")
        if extra:
            problems.append(f"{label} has unpinned rclone modules: {sorted(extra)}")
        for version in versions:
            name = f"rclone-{version}"
            module = mods.get(name)
            if module is None:
                continue
            if module.get("buildsystem") != "simple":
                problems.append(f"{label} {name} is not buildsystem: simple")
            opts = module.get("build-options", {}) or {}
            if "/usr/lib/sdk/golang/bin" not in str(opts.get("append-path", "")):
                problems.append(f"{label} {name} does not use the Go SDK extension")
            commands = "\n".join(str(c) for c in module.get("build-commands", []))
            current = version == versions[0]
            base = "/app/airclone" if current else "/app/airclone/engines"
            prog = f"{base}/rclone" if current else f"{base}/rclone-{version}"
            lib = f"{base}/librclone.so" if current else f"{base}/librclone-{version}.so"
            for token in (prog, lib, f"-X github.com/rclone/rclone/fs.Version={version}",
                          "noselfupdate", "-mod=vendor", "--buildmode=c-shared",
                          "install -d /app/airclone"):
                if token not in commands:
                    problems.append(f"{label} {name} build commands lack {token}")
            if f"rm -f {lib[:-3]}.h" not in commands:
                problems.append(f"{label} {name} does not remove the generated C header")
            if commands.count(f"fs.Version={version}") < 2:
                problems.append(f"{label} {name} does not stamp both program and library")
            sources = module.get("sources", []) or []
            git_sources = [s for s in sources if isinstance(s, dict)
                           and s.get("type") == "git"]
            if len(git_sources) != 1:
                problems.append(f"{label} {name} must have one rclone git source")
            else:
                git = git_sources[0]
                if "github.com/rclone/rclone" not in str(git.get("url", "")):
                    problems.append(f"{label} {name} git url is not rclone upstream")
                if str(git.get("tag")) != version:
                    problems.append(f"{label} {name} tag is {git.get('tag')}, pin is {version}")
                if not FULL_SHA.match(str(git.get("commit", ""))):
                    problems.append(f"{label} {name} has no 40-character commit")
            go_yml = f"rclone-{version}.go.mod.yml"
            if go_yml not in sources:
                problems.append(f"{label} {name} does not include {go_yml}")

    # The generated manifest's rclone modules must be the input's (unchanged by
    # flatpak-flutter's preprocessing).
    for name in sorted(expected_rclone):
        if name in inp_mods and name in man_mods and inp_mods[name] != man_mods[name]:
            problems.append(f"generated manifest's {name} differs from input")

    # Go module source lists: every pinned version has its own vendored list,
    # and no file of another version is left behind.
    found_go = sorted(p.name for p in recipe.glob("rclone-v*.go.mod.yml"))
    expected_go = sorted(f"rclone-{v}.go.mod.yml" for v in versions)
    if found_go != expected_go:
        problems.append(f"rclone Go source lists are {found_go}, expected {expected_go}")
    found_txt = sorted(p.name for p in recipe.glob("rclone-v*.modules.txt"))
    expected_txt = sorted(f"rclone-{v}.modules.txt" for v in versions)
    if found_txt != expected_txt:
        problems.append(f"rclone modules.txt files are {found_txt}, expected {expected_txt}")
    for version in versions:
        yml_path = recipe / f"rclone-{version}.go.mod.yml"
        txt_path = recipe / f"rclone-{version}.modules.txt"
        if not yml_path.is_file() or not txt_path.is_file():
            continue
        txt = txt_path.read_text(encoding="utf-8", errors="replace")
        if not txt.strip() or "## explicit" not in txt:
            problems.append(f"{txt_path.name} is empty or not a Go modules list")
        try:
            items = load_yaml(yml_path)
        except yaml.YAMLError as exc:
            problems.append(f"{yml_path.name} does not parse: {exc}")
            continue
        if not isinstance(items, list) or len(items) < 2:
            problems.append(f"{yml_path.name} is not a Go source list")
            continue
        first = items[0]
        if (not isinstance(first, dict) or first.get("type") != "file"
                or first.get("path") != txt_path.name
                or first.get("dest") != "vendor"
                or first.get("dest-filename") != "modules.txt"):
            problems.append(f"{yml_path.name} does not install {txt_path.name} as vendor/modules.txt")
        dests = set()
        for item in items[1:]:
            if not isinstance(item, dict) or item.get("type") != "archive":
                problems.append(f"{yml_path.name} has a non-archive Go module entry")
                continue
            if not str(item.get("url", "")).startswith("https://proxy.golang.org/"):
                problems.append(f"{yml_path.name} fetches a Go module from elsewhere")
            if not SHA256.match(str(item.get("sha256", ""))):
                problems.append(f"{yml_path.name} has a bad sha256 for {item.get('dest')}")
            dest = str(item.get("dest", ""))
            if not dest.startswith("vendor/") or dest in dests:
                problems.append(f"{yml_path.name} has a bad or duplicate dest {dest}")
            dests.add(dest)

    # The app module builds the bundle and CLI, writes and verifies engines.json,
    # and installs the metadata.
    app_in = inp_mods.get("airclone")
    app = man_mods.get("airclone")
    if not app or not app_in:
        problems.append("manifest lacks the airclone module")
    else:
        if app.get("subdir") != "app":
            problems.append("airclone module does not build in subdir: app")
        opts = app.get("build-options", {}) or {}
        arch = (opts.get("arch") or {})
        for a, path in (("x86_64", "build/linux/x64/release/bundle"),
                        ("aarch64", "build/linux/arm64/release/bundle")):
            if (arch.get(a, {}).get("env", {}).get("BUNDLE_PATH") != path):
                problems.append(f"airclone module has no BUNDLE_PATH for {a}")
        if opts.get("strip") is not False or opts.get("no-debuginfo") is not True:
            problems.append("airclone module must disable stripping and debuginfo")
        commands = "\n".join(str(c) for c in app.get("build-commands", []))
        for token in ("setup-flutter.sh", "flutter build linux --release --no-pub",
                      "dart ../tool/build_cli.dart",
                      "python3 ../tool/desktop_engines.py write-list --platform linux --root /app/airclone",
                      "python3 ../tool/desktop_engines.py verify --platform linux --root /app/airclone",
                      "/app/bin/airclone", "/app/bin/airclone-cli",
                      "linux/packaging/com.gigaionllc.airclone.desktop",
                      "linux/packaging/com.gigaionllc.airclone.metainfo.xml",
                      "linux/packaging/icons/512.png"):
            if token not in commands:
                problems.append(f"airclone build commands lack {token}")
        sources = app.get("sources", []) or []
        for needed in ("generated/sources/pubspec.json",
                       "generated/sources/cargo.json"):
            if needed not in sources:
                problems.append(f"airclone module lacks source {needed}")

    # The generated source lists come from flatpak-flutter: pubspec lock -> every
    # hosted archive and its hash, and the Flutter SDK / Rust toolchain modules.
    pub_sources = []
    pub_path = gen / "sources/pubspec.json"
    if not pub_path.is_file():
        problems.append("generated/sources/pubspec.json is missing")
    else:
        try:
            pub_sources = load_json(pub_path)
        except json.JSONDecodeError as exc:
            problems.append(f"generated/sources/pubspec.json does not parse: {exc}")
    if pub_sources:
        archives = {}
        hashes = {}
        for source in pub_sources:
            if not isinstance(source, dict):
                continue
            if source.get("type") == "archive":
                archives[source.get("url")] = source
            elif source.get("type") == "inline":
                key = (source.get("dest"), source.get("dest-filename"))
                hashes[key] = source.get("contents")
            elif source.get("type") == "git":
                problems.append("generated pubspec sources contain a git dependency")
            elif source.get("type") == "patch":
                patch = recipe / str(source.get("path", ""))
                if not patch.is_file():
                    problems.append(f"generated pubspec patch is missing: {source.get('path')}")
        for lock_rel in ("app/pubspec.lock", "packages/airclone_wire/pubspec.lock"):
            lock = load_yaml(root / lock_rel)
            for name, pkg in (lock.get("packages") or {}).items():
                source = pkg.get("source")
                if source in ("path", "sdk"):
                    continue
                if source != "hosted":
                    problems.append(f"{lock_rel} package {name} has unsupported source {source}")
                    continue
                version = pkg["version"]
                desc = pkg.get("description") or {}
                sha = desc.get("sha256")
                if not sha:
                    problems.append(f"{lock_rel} package {name} has no sha256")
                    continue
                url = f"{PUB_URL}{name}-{version}.tar.gz"
                entry = archives.get(url)
                if entry is None:
                    problems.append(f"{lock_rel}: generated sources lack {name} {version}")
                    continue
                if entry.get("sha256") != sha:
                    problems.append(f"{lock_rel}: {name} {version} sha256 differs from the lock")
                if entry.get("dest") != f"{PUB_DEST}{name}-{version}":
                    problems.append(f"{lock_rel}: {name} {version} has wrong pub cache dest")
                if entry.get("strip-components") != 0:
                    problems.append(f"{lock_rel}: {name} {version} must not strip components")
                hkey = (PUB_HASH_DEST, f"{name}-{version}.sha256")
                if hashes.get(hkey) != sha:
                    problems.append(f"{lock_rel}: {name} {version} missing pub cache hash file")

        # The foreign pdfium archives must be present in the generated pubspec
        # list exactly as foreign.json describes them.
        foreign = load_json(foreign_path)
        foreign_pdfium = ((foreign.get("pdfium_dart") or {}).get("manifest") or {}) \
            .get("sources", [])
        arches = set()
        for source in foreign_pdfium:
            arches.update(source.get("only-arches") or [])
            if not SHA256.match(str(source.get("sha256", ""))):
                problems.append("foreign.json pdfium archive has a bad sha256")
            expected = dict(source)
            expected["dest"] = str(expected.get("dest", "")).replace("$APP", "app")
            if expected not in pub_sources:
                problems.append("foreign.json pdfium archive is missing from generated sources")
        if arches != {"x86_64", "aarch64"}:
            problems.append(f"foreign.json pdfium archives cover {sorted(arches)}, not both arches")
        extra_pubspecs = []
        for entry in foreign.values():
            if isinstance(entry, dict):
                extra_pubspecs.extend(entry.get("extra_pubspecs") or [])
        if "packages/airclone_wire" not in extra_pubspecs:
            problems.append("foreign.json does not add packages/airclone_wire to pubspec sources")
        pdf_ver = ((load_yaml(root / "app/pubspec.lock").get("packages") or {})
                   .get("pdfium_dart") or {}).get("version")
        if pdf_ver and pdf_ver != "0.2.5":
            problems.append(
                f"foreign.json pins pdfium_dart 0.2.5 but app/pubspec.lock has {pdf_ver}; "
                "update foreign.json")

    cargo_path = gen / "sources/cargo.json"
    if not cargo_path.is_file():
        problems.append("generated/sources/cargo.json is missing")
    else:
        try:
            cargo = load_json(cargo_path)
        except json.JSONDecodeError as exc:
            problems.append(f"generated/sources/cargo.json does not parse: {exc}")
            cargo = []
        if not isinstance(cargo, list) or not cargo:
            problems.append("generated/sources/cargo.json is empty")
        else:
            for source in cargo:
                if not isinstance(source, dict):
                    problems.append("generated cargo sources contain a bad entry")
                    continue
                kind = source.get("type")
                if kind == "archive":
                    if not SHA256.match(str(source.get("sha256", ""))):
                        problems.append("generated cargo archive has a bad sha256")
                elif kind == "git":
                    if not FULL_SHA.match(str(source.get("commit", ""))):
                        problems.append("generated cargo git source has no full commit")
                elif kind == "inline":
                    pass
                elif kind == "shell":
                    pass
                else:
                    problems.append(f"generated cargo source has unexpected type {kind}")

    # Flutter SDK and Rust modules referenced by the generated manifest.
    if app:
        child_modules = [m for m in app.get("modules", [])
                         if isinstance(m, str)]
        flutter_tag = None
        for source in app_in.get("sources", []):
            if (isinstance(source, dict) and source.get("type") == "git"
                    and str(source.get("url", "")).startswith(FLUTTER_URL)):
                flutter_tag = str(source.get("tag", ""))
                break
        if not flutter_tag:
            problems.append("input manifest has no Flutter git source with a tag")
        else:
            flutter_mod = gen / "modules" / f"flutter-sdk-{flutter_tag}.json"
            if not flutter_mod.is_file():
                problems.append(f"generated module for Flutter {flutter_tag} is missing")
            elif f"generated/modules/flutter-sdk-{flutter_tag}.json" not in child_modules:
                problems.append(f"generated manifest does not reference Flutter SDK {flutter_tag}")
            else:
                sdk = load_json(flutter_mod)
                if sdk.get("name") != "flutter":
                    problems.append("generated Flutter SDK module is not named flutter")
                archs = set()
                for source in sdk.get("sources", []):
                    archs.update(source.get("only-arches") or [])
                if archs != {"x86_64", "aarch64"}:
                    problems.append("generated Flutter SDK module does not cover both arches")
        rust_mods = [m for m in child_modules if "/rustup-" in m]
        if not rust_mods:
            problems.append("generated manifest has no rustup module")
        for mod in rust_mods:
            if not (recipe / mod).is_file():
                problems.append(f"referenced Rust module is missing: {mod}")

    # The Airclone source pin in the input and generated manifests must agree
    # (URL, and tag/commit when present).
    def airclone_source(doc):
        mod = modules_named(doc).get("airclone") or {}
        for source in mod.get("sources", []):
            if (isinstance(source, dict) and source.get("type") == "git"
                    and "Airclone" in str(source.get("url", ""))):
                return source
        return None

    in_src, man_src = airclone_source(inp), airclone_source(man)
    if not in_src or not man_src:
        problems.append("manifest lacks the Airclone git source")
    else:
        for key in ("url", "tag", "commit"):
            if in_src.get(key) != man_src.get(key):
                problems.append(f"Airclone source {key} differs between input and generated manifest")
        if not (FULL_SHA.match(str(in_src.get("commit", ""))) or in_src.get("tag")):
            problems.append("Airclone source has neither a tag nor a full commit")

    return problems


# --------------------------------------------------------------------------
# Renewal

def rclone_module(version: str, commit: str, current: bool) -> dict:
    name = f"rclone-{version}"
    base = "/app/airclone" if current else "/app/airclone/engines"
    prog = f"{base}/rclone" if current else f"{base}/rclone-{version}"
    lib = f"{base}/librclone.so" if current else f"{base}/librclone-{version}.so"
    header = lib[:-3] + ".h"
    ldflags = f'-s -w -X github.com/rclone/rclone/fs.Version={version}'
    install_dir = "/app/airclone" if current else "/app/airclone/engines"
    return {
        "name": name,
        "buildsystem": "simple",
        "build-options": {
            "append-path": "/usr/lib/sdk/golang/bin",
            "env": {"GOEXPERIMENT": "nodwarf5"},
        },
        "build-commands": [
            f"install -d {install_dir}",
            f'go build -mod=vendor -trimpath -tags noselfupdate -ldflags "{ldflags}" -o {prog} .',
            f'CGO_ENABLED=1 go build -mod=vendor -trimpath -tags noselfupdate '
            f'--buildmode=c-shared -ldflags "{ldflags}" -o {lib} ./librclone',
            f"rm -f {header}",
        ],
        "sources": [
            {
                "type": "git",
                "url": RCLONE_URL,
                "tag": version,
                "commit": commit,
            },
            f"{name}.go.mod.yml",
        ],
    }


class _Dumper(yaml.SafeDumper):
    def increase_indent(self, flow=False, indentless=False):
        return super().increase_indent(flow, False)


def rclone_modules_text(versions: list[str], commits: dict[str, str]) -> str:
    modules = [rclone_module(v, commits[v], i == 0)
               for i, v in enumerate(versions)]
    body = yaml.dump(modules, Dumper=_Dumper, sort_keys=False, width=1000,
                     allow_unicode=False)
    return "".join("  " + line if line.strip() else line
                   for line in body.splitlines(keepends=True))


def replace_rclone_section(text: str, modules_text: str) -> str:
    lines = text.splitlines(keepends=True)
    starts = [i for i, line in enumerate(lines) if BEGIN in line]
    ends = [i for i, line in enumerate(lines) if END in line]
    if len(starts) != 1 or len(ends) != 1 or starts[0] >= ends[0]:
        raise ValueError("flatpak-flutter.yaml needs one BEGIN/END rclone engines section")
    if not modules_text.endswith("\n"):
        modules_text += "\n"
    return "".join(lines[:starts[0] + 1] + [modules_text] + lines[ends[0]:])


def update_app_source(text: str, url: str, tag: str | None,
                      commit: str | None) -> str:
    lines = text.splitlines(keepends=True)
    try:
        start = next(i for i, line in enumerate(lines)
                     if re.match(r"^  - name: airclone\s*$", line))
    except StopIteration:
        raise ValueError("flatpak-flutter.yaml has no airclone module") from None
    for i in range(start + 1, len(lines)):
        if re.match(r"^  - ", lines[i]):
            break
        if lines[i].strip() != "- type: git":
            continue
        block = [i]
        j = i + 1
        while j < len(lines) and lines[j].startswith("        "):
            block.append(j)
            j += 1
        if not any("github.com/GigaionLLC/Airclone" in lines[k] for k in block):
            continue
        new = ["      - type: git\n", f"        url: {url}\n"]
        if tag:
            new.append(f"        tag: {tag}\n")
        if commit:
            new.append(f"        commit: {commit}\n")
        text = "".join(lines[:i] + new + lines[j:])
        return update_pin_comment(text, tag, commit)
    raise ValueError("flatpak-flutter.yaml has no Airclone git source")


PIN_COMMENT = re.compile(
    r"(?m)^# Airclone source pin: commit [0-9a-f]{40} \(the\n"
    r"# ([^\n]+) code, with all four engines\)\.")


def update_pin_comment(text: str, tag: str | None, commit: str | None) -> str:
    """Keep the header's source-pin note in step with the renewed pin."""
    if not commit:
        return text
    version = tag.lstrip("v") if tag else None

    def repl(match: re.Match[str]) -> str:
        return (f"# Airclone source pin: commit {commit} (the\n"
                f"# {version or match.group(1)} code, with all four engines).")

    text, count = PIN_COMMENT.subn(repl, text, count=1)
    if count != 1:
        raise ValueError("flatpak-flutter.yaml has no Airclone source pin comment")
    return text


def update_flutter_source(text: str, version: str) -> str:
    pattern = re.compile(
        r"(?m)^(        url: https://github\.com/flutter/flutter\.git\n)"
        r"(?:        (?:tag|commit): [^\n]+\n)+")
    match = pattern.search(text)
    if not match:
        raise ValueError("flatpak-flutter.yaml has no Flutter git source")
    replacement = match.group(1) + f"        tag: {version}\n"
    return text[:match.start()] + replacement + text[match.end():]


def git_tag_commit(url: str, tag: str, runner=subprocess.run) -> str:
    result = runner(
        ["git", "ls-remote", "--tags", url,
         f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}"],
        capture_output=True, text=True, check=True)
    found = {}
    for line in result.stdout.splitlines():
        if not line.strip():
            continue
        sha, ref = line.split("\t", 1)
        found[ref] = sha
    sha = found.get(f"refs/tags/{tag}^{{}}") or found.get(f"refs/tags/{tag}")
    if not sha or not FULL_SHA.match(sha):
        raise ValueError(f"tag {tag} not found at {url}")
    return sha


def generate_rclone_sources(recipe_dir: Path, versions: list[str],
                            commits: dict[str, str],
                            go_mod: str, work_dir: Path) -> None:
    for old in list(recipe_dir.glob("rclone-v*.go.mod.yml")) + \
            list(recipe_dir.glob("rclone-v*.modules.txt")):
        old.unlink()
    for version in versions:
        src = work_dir / f"rclone-{version}"
        subprocess.run(
            ["git", "clone", "--quiet", "--depth", "1", "--branch", version,
             RCLONE_URL, str(src)], check=True)
        env = dict(os.environ, GOWORK="off")
        subprocess.run(
            [go_mod, "-module-name", f"rclone-{version}",
             "-out", str(recipe_dir), str(src)],
            env=env, check=True)


def renew(root: Path = ROOT, *, app_tag: str | None = None,
          app_commit: str | None = None, app_url: str = APP_URL,
          flutter_version: str | None = None, flatpak_flutter: str | None = None,
          flatpak_go_mod: str | None = None,
          ls_remote=git_tag_commit) -> list[str]:
    recipe = root / "app/linux/flathub"
    input_path = recipe / "flatpak-flutter.yaml"
    text = input_path.read_text(encoding="utf-8")

    if not app_tag and not app_commit:
        raise ValueError("give --app-tag and/or --app-commit")
    if app_tag and not app_commit:
        app_commit = ls_remote(app_url, app_tag)
    if app_commit and not FULL_SHA.match(app_commit):
        raise ValueError(f"not a full commit: {app_commit}")

    if not flutter_version:
        workflow = (root / ".github/workflows/release.yml").read_text(encoding="utf-8")
        match = re.search(r"flutter-version:\s*([0-9][0-9.]*)", workflow)
        if not match:
            raise ValueError("cannot read the Flutter version from release.yml; pass --flutter-version")
        flutter_version = match.group(1)

    versions = pinned_versions(root)
    commits = {v: ls_remote(RCLONE_URL, v) for v in versions}

    flatpak_flutter = flatpak_flutter or os.environ.get("FLATPAK_FLUTTER") \
        or shutil.which("flatpak-flutter")
    if not flatpak_flutter:
        raise ValueError("flatpak-flutter not found; set FLATPAK_FLUTTER")
    go_mod = flatpak_go_mod or os.environ.get("FLATPAK_GO_MOD") \
        or shutil.which("flatpak-go-mod")
    if not go_mod:
        raise ValueError("flatpak-go-mod not found; set FLATPAK_GO_MOD")

    text = update_app_source(text, app_url, app_tag, app_commit)
    text = update_flutter_source(text, flutter_version)
    text = replace_rclone_section(text, rclone_modules_text(versions, commits))

    with tempfile.TemporaryDirectory(prefix="airclone-flathub-renew-") as tmp:
        stage = Path(tmp) / "recipe"
        stage.mkdir()
        for name in ("foreign.json",):
            shutil.copyfile(recipe / name, stage / name)
        shutil.copytree(recipe / "flatpak-modules", stage / "flatpak-modules")
        (stage / "flatpak-flutter.yaml").write_text(text, encoding="utf-8")
        generate_rclone_sources(stage, versions, commits, go_mod, Path(tmp))

        cmd = [flatpak_flutter, "flatpak-flutter.yaml"]
        if str(flatpak_flutter).endswith(".py"):
            cmd = [sys.executable, str(flatpak_flutter), "flatpak-flutter.yaml"]
        subprocess.run(cmd, cwd=stage, check=True)

        manifest = stage / "com.gigaionllc.airclone.yaml"
        generated = stage / "generated"
        if not manifest.is_file() or not generated.is_dir():
            raise ValueError("flatpak-flutter did not write the generated manifest and sources")
        input_path.write_text(text, encoding="utf-8")
        for old in list(recipe.glob("rclone-v*.go.mod.yml")) + \
                list(recipe.glob("rclone-v*.modules.txt")):
            old.unlink()
        for old in stage.glob("rclone-v*"):
            if old.is_file():
                shutil.copyfile(old, recipe / old.name)
        shutil.copyfile(manifest, recipe / manifest.name)
        target_gen = recipe / "generated"
        if target_gen.exists():
            shutil.rmtree(target_gen)
        shutil.copytree(generated, target_gen)

    return check(root)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check", help="validate the recipe and generated offline lists")
    renew_p = sub.add_parser("renew", help="renew pins and offline sources for a new version")
    renew_p.add_argument("--app-tag", help="new Airclone git tag, for example v1.6.0")
    renew_p.add_argument("--app-commit", help="full commit for the tag (resolved when omitted)")
    renew_p.add_argument("--app-url", default=APP_URL)
    renew_p.add_argument("--flutter-version",
                         help="Flutter tag (default: flutter-version in release.yml)")
    renew_p.add_argument("--flatpak-flutter",
                         help="flatpak-flutter executable (default: FLATPAK_FLUTTER or PATH)")
    renew_p.add_argument("--flatpak-go-mod",
                         help="flatpak-go-mod executable (default: FLATPAK_GO_MOD or PATH)")
    args = parser.parse_args(argv)
    try:
        if args.command == "check":
            problems = check()
            if problems:
                for problem in problems:
                    print(f"error: {problem}", file=sys.stderr)
                return 1
            print("flathub recipe: pins, offline sources and manifest agree")
            return 0
        problems = renew(
            app_tag=args.app_tag, app_commit=args.app_commit, app_url=args.app_url,
            flutter_version=args.flutter_version,
            flatpak_flutter=args.flatpak_flutter,
            flatpak_go_mod=args.flatpak_go_mod)
        if problems:
            for problem in problems:
                print(f"error: {problem}", file=sys.stderr)
            return 1
        print("flathub recipe renewed")
        return 0
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
