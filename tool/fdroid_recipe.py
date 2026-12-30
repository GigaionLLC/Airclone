#!/usr/bin/env python3
"""Check the draft F-Droid recipe against the repo's one pin list.

The recipe lives in dev/fdroid/com.gigaionllc.airclone.yml (and a working copy
for the fdroiddata fork in the shared scratch folder). It deliberately names no
rclone version: every build entry calls tool/build_android_engines.py, which
reads dev/rclone-versions.json, and passes AIRCLONE_OLDER_ENGINES=true so the
APK carries the same four-version switch as the direct APK.

    python3 tool/fdroid_recipe.py check [--recipe PATH]
    python3 tool/fdroid_recipe.py check --recipe ...
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
RECIPE = ROOT / "dev/fdroid/com.gigaionllc.airclone.yml"
PIN = ROOT / "dev/rclone-versions.json"
PUBSPEC = ROOT / "app/pubspec.yaml"
# ABI in the APK: (flutter --target-platform, Flutter split version-code base)
ABIS = {
    "armeabi-v7a": ("android-arm", 1000),
    "arm64-v8a": ("android-arm64", 2000),
    "x86_64": ("android-x64", 4000),
}
HOOK_ABI = {"armeabi-v7a": "armeabi-v7a", "arm64-v8a": "arm64", "x86_64": "x86_64"}
GO_MIN = (1, 26)  # rclone 1.76 needs go1.26 or newer


def pubspec_version(root: Path) -> tuple[str, int]:
    text = (root / "app/pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"(?m)^version:\s*([^\s+]+)\+(\d+)\s*$", text)
    if not match:
        raise ValueError("app/pubspec.yaml has no version: X.Y.Z+N line")
    return match.group(1), int(match.group(2))


def _commands(build: dict, key: str) -> str:
    """The folded strings of a prebuild/build list, flattened for matching."""
    return " ".join(" ".join(str(line).split()) for line in build.get(key, []) or [])


def check_recipe(recipe_path: Path = RECIPE, root: Path = ROOT) -> list[str]:
    problems: list[str] = []
    try:
        doc = yaml.safe_load(recipe_path.read_text(encoding="utf-8"))
    except (OSError, yaml.YAMLError) as exc:
        return [f"{recipe_path}: {exc}"]
    if not isinstance(doc, dict):
        return [f"{recipe_path}: not a metadata mapping"]
    try:
        version, build_number = pubspec_version(root)
    except (OSError, ValueError) as exc:
        return [str(exc)]

    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import build_android_engines  # noqa: E402
    import engine_versions  # noqa: E402

    try:
        pins = engine_versions.read()
    except (AssertionError, KeyError, ValueError) as exc:
        return [f"dev/rclone-versions.json: {exc}"]
    versions = [pins["current"]["version"], *[x["version"] for x in pins["older"]]]
    series = [v.rsplit(".", 1)[0] for v in versions]
    if len(versions) != 4 or len(set(versions)) != 4:
        problems.append(f"dev/rclone-versions.json does not pin four versions: {versions}")
    places = build_android_engines.places(pins, list(ABIS))
    for abi in ABIS:
        built = sorted(v for v, a, _ in places if a == abi)
        if built != sorted(versions):
            problems.append(f"build_android_engines.py does not build all pins for {abi}: {built}")

    builds = doc.get("Builds") or []
    if not isinstance(builds, list):
        return problems + [f"{recipe_path}: Builds is not a list"]
    seen: dict[str, dict] = {}
    go_pins: set[tuple[str, str]] = set()
    for build in builds:
        if not isinstance(build, dict):
            continue
        out = str(build.get("output", ""))
        match = re.search(r"app-(armeabi-v7a|arm64-v8a|x86_64)-release\.apk$", out)
        if not match:
            problems.append(f"build output is not one of the three split APKs: {out}")
            continue
        abi = match.group(1)
        if abi in seen:
            problems.append(f"more than one build for {abi}")
        seen[abi] = build
        base = ABIS[abi][1]
        if str(build.get("versionName")) != version:
            problems.append(f"{abi}: versionName {build.get('versionName')} is not {version}")
        if build.get("versionCode") != base + build_number:
            problems.append(
                f"{abi}: versionCode {build.get('versionCode')} is not {base}+{build_number}")
        if build.get("subdir") != "app":
            problems.append(f"{abi}: subdir is not app")
        if build.get("commit") not in ("0", None) and not re.fullmatch(
                r"[0-9a-f]{40}", str(build.get("commit", ""))):
            problems.append(f"{abi}: commit is neither '0' nor a full SHA-1")

        prebuild = _commands(build, "prebuild")
        build_cmds = _commands(build, "build")
        if "AIRCLONE_FDROID=1 python3 ../tool/fdroid_hooks.py prepare" not in prebuild:
            problems.append(f"{abi}: prebuild does not run tool/fdroid_hooks.py with AIRCLONE_FDROID=1")
        if f"--abi {HOOK_ABI[abi]}" not in prebuild:
            problems.append(f"{abi}: fdroid_hooks.py is not given --abi {HOOK_ABI[abi]}")

        # All four engines come from the one script, which reads the pin file.
        if "python3 ../tool/build_android_engines.py" not in build_cmds:
            problems.append(f"{abi}: build does not run tool/build_android_engines.py")
        engine_cmds = [c for c in (build.get("build") or [])
                       if "tool/build_android_engines.py" in str(c)]
        if len(engine_cmds) != 1:
            problems.append(f"{abi}: expected one build_android_engines.py command")
        else:
            cmd = " ".join(str(engine_cmds[0]).split())
            if f"--abis {abi}" not in cmd:
                problems.append(f"{abi}: build_android_engines.py does not use --abis {abi}")
            if "--current-only" in cmd:
                problems.append(f"{abi}: build_android_engines.py is asked for the current engine only")
            if "--ndk" not in cmd:
                problems.append(f"{abi}: build_android_engines.py is not given --ndk")

        # The same switch as the direct APK, and no Google Play library/mark.
        flutter_lines = [str(c) for c in build.get("build", [])
                         if "flutter build apk" in str(c)]
        if len(flutter_lines) != 1:
            problems.append(f"{abi}: expected one flutter build apk command")
        else:
            cmd = " ".join(flutter_lines[0].split())
            if "--dart-define=AIRCLONE_OLDER_ENGINES=true" not in cmd:
                problems.append(f"{abi}: flutter build lacks --dart-define=AIRCLONE_OLDER_ENGINES=true")
            if "AIRCLONE_PLAY" in cmd or "AIRCLONE_PLAY_BUNDLE" in cmd:
                problems.append(f"{abi}: flutter build sets an AIRCLONE_PLAY mark")
            if "--target-platform=" + ABIS[abi][0] not in cmd:
                problems.append(f"{abi}: flutter target is not {ABIS[abi][0]}")
            if "--build-number=$(($$VERCODE$$ % 1000))" not in cmd:
                problems.append(f"{abi}: flutter build number is not the recipe versionCode's last 3 digits")

        # One Go version, newer than rclone's minimum, used by every ABI.
        go_urls = re.findall(r"https://go\.dev/dl/(go(\d+)\.(\d+)\.(\d+))\.linux-amd64\.tar\.gz", build_cmds)
        if len(go_urls) != 1:
            problems.append(f"{abi}: expected one Go Linux tarball")
        else:
            name, major, minor, patch = go_urls[0]
            if (int(major), int(minor)) < GO_MIN:
                problems.append(f"{abi}: Go {name} is older than rclone's go1.{GO_MIN[1]}")
            sums = re.findall(
                r'echo "([0-9a-f]{64})\s+/tmp/go\.tar\.gz" \| sha256sum -c', build_cmds)
            if len(sums) != 1:
                problems.append(f"{abi}: expected one Go tarball SHA-256 check")
            else:
                go_pins.add((name, sums[0]))

    for abi in ABIS:
        if abi not in seen:
            problems.append(f"recipe has no build for {abi}")
    if len(go_pins) > 1:
        problems.append(f"build entries use different Go pins: {sorted(go_pins)}")

    # Recipe/version bookkeeping outside Builds.
    for key, expected in (("CurrentVersion", version),):
        if str(doc.get(key)) != expected:
            problems.append(f"{key} is {doc.get(key)}, expected {expected}")
    if seen.get("arm64-v8a") and doc.get("CurrentVersionCode") != seen["arm64-v8a"].get("versionCode"):
        problems.append(
            f"CurrentVersionCode {doc.get('CurrentVersionCode')} is not the arm64 build's code")
    ops = [str(x) for x in (doc.get("VercodeOperation") or [])]
    expected_ops = {f"{base} + %c" for _, base in ABIS.values()}
    if set(ops) != expected_ops or len(ops) != 3:
        problems.append(f"VercodeOperation {ops} is not {sorted(expected_ops)}")

    # The pins may live only in dev/rclone-versions.json: no rclone version or
    # prebuilt rclone URL may be hardcoded in the recipe text (comments too).
    raw = recipe_path.read_text(encoding="utf-8")
    for version_text in versions:
        bare = version_text.lstrip("v")
        for needle in (version_text, bare):
            if re.search(rf"(?<![\d.]){re.escape(needle)}(?![\d.])", raw):
                problems.append(
                    f"recipe hardcodes rclone version {needle}; pins must come from "
                    "dev/rclone-versions.json only")
    for prefix in series:
        bare = prefix.lstrip("v")
        if re.search(rf"(?<![\d.]){re.escape(bare)}(?![\d.])", raw):
            problems.append(
                f"recipe hardcodes rclone series {bare}; pins must come from "
                "dev/rclone-versions.json only")
    for banned in ("downloads.rclone.org", "github.com/rclone/rclone", "rclone@v"):
        if banned in raw:
            problems.append(f"recipe fetches rclone outside the pinned build script: {banned}")
    for build in builds:
        if isinstance(build, dict):
            if any("rclone" in str(s) for s in build.get("srclibs", []) or []):
                problems.append("recipe lists an rclone srclib; rclone is built by the repo script")
    return problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("check",))
    parser.add_argument("--recipe", type=Path, default=RECIPE)
    args = parser.parse_args(argv)
    problems = check_recipe(args.recipe)
    if problems:
        for problem in problems:
            print(f"error: {problem}", file=sys.stderr)
        return 1
    print("fdroid recipe: matches dev/rclone-versions.json and app/pubspec.yaml")
    return 0


if __name__ == "__main__":
    sys.exit(main())
