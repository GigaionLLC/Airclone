#!/usr/bin/env python3
"""Cross-compiles rclone for Android: every version in dev/rclone-versions.json.

    python3 tool/build_android_engines.py --ndk "$ANDROID_HOME/ndk/28.2.13676358"

The current one becomes app/android/app/src/main/jniLibs/<abi>/librclone.so and
the older one app/android/engines/<series>/<abi>/librclone_<series>.so ("175"
for v1.75.x), where the Gradle files look. Each is built with its version set,
or it would call itself -DEV. Needs Go. Standard library only.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import engine_versions  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "app" / "android" / "app" / "src" / "main" / "jniLibs"
OLDER = ROOT / "app" / "android" / "engines"
# ABI: GOARCH, the NDK compiler's prefix, GOARM
ABIS = {
    "arm64-v8a": ("arm64", "aarch64-linux-android", ""),
    "armeabi-v7a": ("arm", "armv7a-linux-androideabi", "7"),
    "x86_64": ("amd64", "x86_64-linux-android", ""),
}


def series_digits(version: str) -> str:
    """v1.75.2 -> 175: what the file and the module are named after."""
    major, minor, _ = version.removeprefix("v").split(".")
    return major + minor


def places(data: dict, abis) -> list[tuple[str, str, Path]]:
    """(version, abi, file) of every engine."""
    found = [(data["current"]["version"], abi, MAIN / abi / "librclone.so")
             for abi in abis]
    for item in ([data["older"]] if data.get("older") else []):
        digits = series_digits(item["version"])
        found += [(item["version"], abi, OLDER / digits / abi / f"librclone_{digits}.so")
                  for abi in abis]
    return found


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ndk", required=True)
    parser.add_argument("--api", default="24", help="at most the app's minSdk")
    parser.add_argument("--abis", default=",".join(ABIS))
    parser.add_argument("--current-only", action="store_true")
    args = parser.parse_args()
    abis = args.abis.split(",")
    data = engine_versions.read()
    if args.current_only:
        data = {"current": data["current"]}
    host = "darwin-x86_64" if sys.platform == "darwin" else "linux-x86_64"
    bin_dir = Path(args.ndk) / "toolchains" / "llvm" / "prebuilt" / host / "bin"

    # A series that is no longer offered must not stay in the next build.
    shutil.rmtree(OLDER, ignore_errors=True)
    with tempfile.TemporaryDirectory() as work:
        version_built = None
        for version, abi, out in places(data, abis):
            if version != version_built:
                module = Path(work) / version
                module.mkdir()
                subprocess.run(["go", "mod", "init", "rclone-android-build"],
                               cwd=module, check=True)
                subprocess.run(["go", "get", f"github.com/rclone/rclone@{version}"],
                               cwd=module, check=True)
                version_built = version
            goarch, prefix, goarm = ABIS[abi]
            compiler = bin_dir / f"{prefix}{args.api}-clang"
            if not compiler.exists():
                sys.exit(f"NDK compiler missing: {compiler}")
            out.parent.mkdir(parents=True, exist_ok=True)
            env = {**os.environ, "GOOS": "android", "GOARCH": goarch, "GOARM": goarm,
                   "CGO_ENABLED": "1", "CC": str(compiler),
                   "CGO_LDFLAGS": "-fuse-ld=lld -Wl,--hash-style=both -s"}
            print(f"== rclone {version} for {abi}", flush=True)
            # noselfupdate: it would try to replace a file of the installed app.
            subprocess.run(
                ["go", "build", "-tags", "android noselfupdate", "-trimpath",
                 "-ldflags",
                 f"-s -w -buildid= -X github.com/rclone/rclone/fs.Version={version}",
                 "-o", str(out), "github.com/rclone/rclone"],
                cwd=module, env=env, check=True)


if __name__ == "__main__":
    main()
