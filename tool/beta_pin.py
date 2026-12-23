#!/usr/bin/env python3
"""The beta of rclone that a TEST release of Airclone can carry (dev/beta-engine.md).

dev/rclone-beta-pin.json names it, with the SHA-256 of each file: upstream
publishes no sums for betas, so these are of files that one of us has looked at.
Empty, as it always is on main, means that this script does nothing at all.

    python tool/beta_pin.py make 1.77.0-beta.10947.8c7410122
        Download the files, print a pin for them.
    python tool/beta_pin.py check [--tag v1.2.0-rc1] [--branch main]
        The pin is well-formed and may be in that tag or branch.
    python tool/beta_pin.py bundle --platform windows-amd64 --dest DIR
        Put the pinned beta over the rclone in DIR (release.yml).
    python tool/beta_pin.py store --tag v1.2.0 [--package airclone.msix]
        Neither that tag nor that package carries a beta (the store lanes).

A final tag with a beta is refused at every one of these. Standard library only,
ASCII output only (AGENT.md rule 12). Exit 1 = refused.
"""
from __future__ import annotations

import argparse
import base64
import email.utils
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PIN = "dev/rclone-beta-pin.json"
RELEASE_YML = ".github/workflows/release.yml"
# Beside the program. The app reads it (kBetaNoteFile in beta_engine.dart).
NOTE = "rclone-beta.json"
PLATFORMS = ("windows-amd64", "linux-amd64", "linux-arm64")
HOST = "https://beta.rclone.org"
MAX_ZIP = 150 * 1024 * 1024
MAX_PROGRAM = 400 * 1024 * 1024

BETA = re.compile(r"v(\d{1,3})\.(\d{1,3})\.(\d{1,3})-beta\.\d{1,7}\.[0-9a-f]{7,40}")
STABLE = re.compile(r"^  RCLONE_VERSION: v(\d+)\.(\d+)\.(\d+)\s*$", re.M)
# Everything else, a final vX.Y.Z above all, may not carry a beta.
TEST_TAG = re.compile(r"v\d+\.\d+\.\d+-(?:rc|beta)[.-]?\d*")


class Refused(Exception):
    """Why not, for the log."""


def read_pin(text: str) -> dict | None:
    """The pin, or None when it is empty. Refused when it is anything between."""
    try:
        data = json.loads(text)
    except ValueError as e:
        raise Refused(f"{PIN} is not valid JSON: {e}") from None
    if not isinstance(data, dict) or set(data) != {"version", "built", "sha256"}:
        raise Refused(f"{PIN} must have version, built and sha256, and nothing else")
    sums = data["sha256"]
    if not isinstance(sums, dict) or set(sums) != set(PLATFORMS):
        raise Refused(f"{PIN}: sha256 must name {', '.join(PLATFORMS)}")
    if not any([data["version"], data["built"], *sums.values()]):
        return None
    if not BETA.fullmatch(str(data["version"])):
        raise Refused(f"{PIN}: '{data['version']}' is not the whole version of a beta")
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(data["built"])):
        raise Refused(f"{PIN}: built must be a date such as 2026-12-21")
    for platform, digest in sums.items():
        if not re.fullmatch(r"[0-9a-f]{64}", str(digest)):
            raise Refused(f"{PIN}: no SHA-256 for {platform}")
    return data


def check(pin: dict | None, release_yml: str, tag: str = "", branch: str = "") -> None:
    if pin is None:
        return
    version = pin["version"]
    if tag and not TEST_TAG.fullmatch(tag):
        raise Refused(
            f"{tag} is not a test release, and {PIN} names rclone {version}. Only a "
            "tag like v1.2.0-rc1 or v1.2.0-beta1 may carry a beta. Empty the pin.")
    if branch == "main":
        raise Refused(
            f"{PIN} names rclone {version}, and final releases are made from main. "
            "They may not carry a beta. Tag the test release on its own branch, and "
            "empty the pin before this is merged.")
    stable = STABLE.search(release_yml)
    if not stable:
        raise Refused(f"no RCLONE_VERSION in {RELEASE_YML}")
    # 1.77.0-beta comes before 1.77.0.
    want = tuple(map(int, BETA.fullmatch(version).groups()))
    have = tuple(map(int, stable.groups()))
    if want <= have:
        raise Refused(f"rclone {version} is older than the stable pin v{'.'.join(map(str, have))}")


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # urllib then raises the 3xx as an HTTPError


def download(version: str, platform: str) -> tuple[bytes, str]:
    """The zip and the day it was built."""
    url = f"{HOST}/{version}/rclone-{version}-{platform}.zip"
    request = urllib.request.Request(url, headers={"User-Agent": "airclone-build"})
    last = None
    for _ in range(3):
        try:
            with urllib.request.build_opener(_NoRedirect).open(request, timeout=60) as r:
                data = r.read(MAX_ZIP + 1)
                stamp = r.headers.get("Last-Modified", "")
            break
        except urllib.error.HTTPError as e:
            if e.code < 500:
                raise Refused(f"{url}: HTTP {e.code}. rclone removes old betas.") from None
            last = e
        except OSError as e:
            last = e
    else:
        raise Refused(f"{url}: {last}")
    if len(data) > MAX_ZIP:
        raise Refused(f"{url} is far bigger than rclone is")
    try:
        built = email.utils.parsedate_to_datetime(stamp).date().isoformat()
    except (TypeError, ValueError):
        built = ""
    return data, built


def program_in(data: bytes, version: str, platform: str) -> tuple[str, bytes]:
    name = "rclone.exe" if platform.startswith("windows") else "rclone"
    path = f"rclone-{version}-{platform}/{name}"
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            if z.getinfo(path).file_size > MAX_PROGRAM:
                raise Refused(f"{path} is far bigger than rclone is")
            return name, z.read(path)
    except (KeyError, zipfile.BadZipFile) as e:
        raise Refused(f"no {path} in the download: {e}") from None


def says(program: str) -> str:
    # rclone takes RCLONE_VERSION, the name of our stable pin, for its flag
    # --version and stops.
    env = {k: v for k, v in os.environ.items() if k != "RCLONE_VERSION"}
    out = subprocess.run([program, "version"], capture_output=True, text=True,
                         env=env, timeout=120).stdout
    return out.split("\n")[0].strip()


def bundle(pin: dict | None, platform: str, dest: str, fetch=download, ask=says) -> str:
    """Puts the beta in [dest]. Returns its version, or "" when there is none."""
    if pin is None:
        return ""
    version = pin["version"]
    data, _ = fetch(version, platform)
    digest = hashlib.sha256(data).hexdigest()
    if digest != pin["sha256"][platform]:
        raise Refused(f"SHA-256 of rclone {version} {platform} is {digest}, "
                      f"the pin says {pin['sha256'][platform]}")
    name, program = program_in(data, version, platform)
    target = os.path.join(dest, name)
    if not os.path.isfile(target):
        raise Refused(f"there is no stable rclone at {target} to replace")
    with open(target, "wb") as f:
        f.write(program)
    os.chmod(target, 0o755)
    reported = ask(target)
    if reported != f"rclone {version}":
        raise Refused(f"the program says '{reported}', not 'rclone {version}'")
    with open(os.path.join(dest, NOTE), "w", encoding="ascii", newline="\n") as f:
        json.dump({"version": version, "built": pin["built"]}, f)
    return version


def pin_at(tag: str, gh) -> dict | None:
    """The pin as it is in [tag]. A tag from before there was one has none."""
    if not re.fullmatch(r"v[0-9A-Za-z.-]+", tag):
        raise Refused(f"'{tag}' is not a release tag")
    folder, name = PIN.split("/")
    # The list first: a 404 for the file alone could also be a failure.
    names = [e["name"] for e in json.loads(gh(f"contents/{folder}?ref={tag}"))]
    if name not in names:
        return None
    content = json.loads(gh(f"contents/{PIN}?ref={tag}"))["content"]
    return read_pin(base64.b64decode(content).decode("utf-8"))


def refuse_in_store(tag: str, package: str, gh) -> None:
    pin = pin_at(tag, gh)
    if pin is not None:
        raise Refused(f"{tag} carries rclone {pin['version']}, a beta. That never goes to a store.")
    if package:
        with zipfile.ZipFile(package) as z:
            if any(n.split("/")[-1] == NOTE for n in z.namelist()):
                raise Refused(f"{package} carries a beta of rclone. That never goes to a store.")


def _gh(path: str) -> str:
    repo = os.environ.get("GH_REPO") or os.environ["GITHUB_REPOSITORY"]
    r = subprocess.run(["gh", "api", f"repos/{repo}/{path}"], capture_output=True, text=True)
    if r.returncode != 0:
        raise Refused(f"could not read {path}: {r.stderr.strip()}")
    return r.stdout


def make(version: str) -> dict:
    version = "v" + version.removeprefix("v")
    if not BETA.fullmatch(version):
        raise Refused(f"'{version}' is not the whole version of a beta")
    pin = {"version": version, "built": "", "sha256": {}}
    for platform in PLATFORMS:
        data, built = download(version, platform)
        program_in(data, version, platform)
        pin["built"] = max(pin["built"], built)
        pin["sha256"][platform] = hashlib.sha256(data).hexdigest()
    return pin


def _read(path: str) -> str:
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="The beta of rclone in a test release.")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("make").add_argument("version")
    p = commands.add_parser("check")
    p.add_argument("--tag", default="")
    p.add_argument("--branch", default="")
    p = commands.add_parser("bundle")
    p.add_argument("--platform", required=True, choices=PLATFORMS)
    p.add_argument("--dest", required=True)
    p = commands.add_parser("store")
    p.add_argument("--tag", required=True)
    p.add_argument("--package", default="")
    args = parser.parse_args(argv)
    try:
        if args.command == "make":
            print(json.dumps(make(args.version), indent=2))
            return 0
        if args.command == "store":
            refuse_in_store(args.tag, args.package, _gh)
            print(f"{args.tag} carries no beta of rclone.")
            return 0
        pin = read_pin(_read(PIN))
        # Also for a build started by hand on a tag, which has no `release` job
        # that could stop it.
        ref = os.environ.get("GITHUB_REF", "")
        tag = ref[len("refs/tags/"):] if ref.startswith("refs/tags/") else ""
        if args.command == "check":
            check(pin, _read(RELEASE_YML), args.tag or tag, args.branch)
            print(f"beta pin: {pin['version'] if pin else 'none'}")
            return 0
        check(pin, _read(RELEASE_YML), tag)
        version = bundle(pin, args.platform, args.dest)
        print(f"bundled the beta rclone {version}, not the stable one" if version
              else "no beta of rclone is pinned; the stable one stays")
        if os.environ.get("GITHUB_OUTPUT"):
            with open(os.environ["GITHUB_OUTPUT"], "a", encoding="ascii") as f:
                f.write(f"version={version}\n")
        return 0
    except Refused as e:
        print(f"::error::{e}")
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
