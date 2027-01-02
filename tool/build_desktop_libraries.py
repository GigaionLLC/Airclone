#!/usr/bin/env python3
"""Build librclone for the two rclone versions pinned in dev/rclone-versions.json.

    python3 tool/build_desktop_libraries.py --platform linux|windows|macos --out DIR

Writes the current version to DIR/librclone.dll|so|dylib and the older one to
DIR/engines/librclone-vX.Y.Z.dll|so|dylib, the names tool/desktop_engines.py
expects. Linux and Windows build for the host processor natively (one runner
for each). macOS builds a universal dylib (arm64 + x86_64) with lipo, as
dev/desktop/build-librclone.sh does.

Flags are the ones today: tags `noselfupdate`, `-trimpath`,
`-ldflags "-s -w -X github.com/rclone/rclone/fs.Version=<version>"` (without
the stamp a module build calls itself vX.Y.Z-DEV and the app refuses it);
Windows also `-extldflags "-static"` so the DLL has no mingw runtime deps.
Rclone's own librclone package is built (`github.com/rclone/rclone/librclone`).

Each version has its OWN Go module directory under ~/.airclone-librclone-desktop
(a shared go.mod keeps the newer dependencies when an older rclone is asked
for); the module cache is shared. Needs Go 1.24+ and a C compiler. Standard
library only, ASCII output only.
"""
from __future__ import annotations

import argparse
import os
import platform
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import desktop_engines as de  # noqa: E402
import engine_versions  # noqa: E402

WORK_ROOT = Path.home() / ".airclone-librclone-desktop"


def remove_headers(folder: Path) -> None:
    """Delete Go's generated C header files (`foo.so` -> `foo.h`)."""
    if not folder.is_dir():
        return
    for path in list(folder.glob("*.h")):
        if path.is_file():
            path.unlink()


def build_one(version: str, out: Path, os_name: str, goarch: str,
              cc: str, work_root: Path = WORK_ROOT, reuse: bool = False) -> None:
    if reuse and out.is_file() and out.stat().st_size > 0:
        header = out.with_suffix(".h")
        if header.is_file():
            header.unlink()
        print(f"== librclone {version} for {os_name}/{goarch}: cached {out}")
        return
    work = work_root / version
    work.mkdir(parents=True, exist_ok=True)
    if not (work / "go.mod").exists():
        subprocess.run(["go", "mod", "init", "rclone-librclone-build"],
                       cwd=work, check=True)
    subprocess.run(["go", "get", f"github.com/rclone/rclone@{version}"],
                   cwd=work, check=True)

    env = dict(os.environ)
    env.update({"GOOS": os_name, "GOARCH": goarch, "CGO_ENABLED": "1",
                "CC": cc})
    ldflags = f"-s -w -X github.com/rclone/rclone/fs.Version={version}"
    if os_name == "windows":
        ldflags += ' -extldflags "-static"'
    out.parent.mkdir(parents=True, exist_ok=True)
    cmd = ["go", "build", "-tags", "noselfupdate", "-trimpath",
           "-ldflags", ldflags, "--buildmode=c-shared", "-o", str(out),
           "github.com/rclone/rclone/librclone"]
    print(f"== librclone {version} for {os_name}/{goarch}", flush=True)
    subprocess.run(cmd, cwd=work, env=env, check=True)
    # c-shared writes a C header next to the library; packages must not carry
    # it (engines/ is exactly the listed libraries, engines.json and licences).
    header = out.with_suffix(".h")
    if header.is_file():
        header.unlink()
    if out.is_file():
        os.chmod(out, 0o755)


def lipo_create(inputs: list[str], output: Path) -> None:
    subprocess.run(["lipo", "-create", *inputs, "-output", str(output)], check=True)


def build_platform(platform_name: str, out: Path, data: dict | None = None,
                   uname: str | None = None, lipo=lipo_create,
                   reuse: bool = False) -> None:
    data = data or engine_versions.read()
    # Go runs in a folder of its own, so a relative path would end up there.
    out = out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    # A cached/old artifact directory may still hold headers from an earlier
    # build, or a library of one of the two dropped versions; clean both the
    # root and engines/ before and after building. Only the exact retired names
    # are removed, never a whole folder.
    remove_headers(out)
    remove_headers(out / "engines")
    de.remove_retired_engines(out / "engines", platform_name)
    uname = uname or platform.machine()
    current = data["current"]["version"]
    ext = ""
    if platform_name == "windows":
        ext = ".dll"
        for item in [data["current"], data["older"]]:
            v = item["version"]
            dest = (out / "librclone.dll" if v == current else
                    out / "engines" / f"librclone-{v}.dll")
            if reuse and dest.is_file() and dest.stat().st_size > 0:
                print(f"== librclone {v} for windows/amd64: cached {dest}")
                continue
            build_one(v, dest, "windows", "amd64", "gcc")
    elif platform_name == "linux":
        ext = ".so"
        goarch = {"x86_64": "amd64", "amd64": "amd64",
                  "aarch64": "arm64", "arm64": "arm64"}.get(uname)
        if goarch is None:
            raise ValueError(f"unsupported Linux architecture: {uname}")
        for item in [data["current"], data["older"]]:
            v = item["version"]
            dest = (out / "librclone.so" if v == current else
                    out / "engines" / f"librclone-{v}.so")
            if reuse and dest.is_file() and dest.stat().st_size > 0:
                print(f"== librclone {v} for linux/{goarch}: cached {dest}")
                continue
            build_one(v, dest, "linux", goarch, "gcc")
    elif platform_name == "macos":
        ext = ".dylib"
        for item in [data["current"], data["older"]]:
            v = item["version"]
            dest = (out / "librclone.dylib" if v == current else
                    out / "engines" / f"librclone-{v}.dylib")
            if reuse and dest.is_file() and dest.stat().st_size > 0:
                print(f"== librclone {v} for darwin/universal: cached {dest}")
                continue
            with tempfile.TemporaryDirectory() as temp:
                arm = Path(temp) / "arm64.dylib"
                amd = Path(temp) / "amd64.dylib"
                build_one(v, arm, "darwin", "arm64", "clang -arch arm64")
                build_one(v, amd, "darwin", "amd64", "clang -arch x86_64")
                dest.parent.mkdir(parents=True, exist_ok=True)
                lipo([str(arm), str(amd)], dest)
                os.chmod(dest, 0o755)
    else:
        raise ValueError(f"unknown platform {platform_name}")
    remove_headers(out)
    remove_headers(out / "engines")
    for path in sorted(out.rglob(f"librclone*{ext}")):
        if path.is_file():
            print(f"  {path}  {path.stat().st_size / (1024 * 1024):.1f} MB")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", required=True,
                        choices=("windows", "linux", "macos"))
    parser.add_argument("--out", required=True)
    parser.add_argument("--reuse", action="store_true",
                        help="keep a library that is already there (CI cache)")
    args = parser.parse_args(argv)
    try:
        build_platform(args.platform, Path(args.out), reuse=args.reuse)
    except (ValueError, OSError, subprocess.CalledProcessError) as e:
        print(f"::error::{e}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
