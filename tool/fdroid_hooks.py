#!/usr/bin/env python3
"""Build hooks for the F-Droid recipe of Airclone.

The recipe in fdroiddata calls this script only when it builds from source
for F-Droid. Normal builds, CI and the store builds never set
AIRCLONE_FDROID=1 and never call it, so nothing here changes them.

What it does for an F-Droid build (after `flutter pub get`):
  * patches the pub-cache copy of pdfium_dart so its build hook copies the
    locally built libpdfium.so (--pdfium-so) instead of downloading
    a prebuilt archive from GitHub;
  * patches media_kit_libs_android_video so Gradle does not download the
    prebuilt libmpv jars; the recipe builds and copies them itself;
  * turns off the dependency metadata block that Gradle adds to the APK;
  * removes the Google Play library and the code that uses it (the older
    engines as Play modules), which is not free software; an F-Droid build
    builds all four rclone versions from source into the APK instead
    (tool/build_android_engines.py), with no Play library;
  * removes the cloud service logo assets, which are trademarks of their
    owners and not under Airclone's license (the app falls back to its own
    cloud icon), and drops their entries from app/pubspec.yaml.

Every patch must find exactly what it expects and checks its own result, so a
changed upstream line stops the build. The app's tests are run on the
unmodified tree: some of them load every service logo and fail after this hook.

Usage (from anywhere, with AIRCLONE_FDROID=1):
  python3 tool/fdroid_hooks.py prepare --pub-cache /path/to/.pub-cache --pdfium-so /path/libpdfium.so

Only the Python standard library is used.
"""

import argparse
import os
import re
import shutil
import sys
from pathlib import Path

PDFIUM_DART = "pdfium_dart-0.2.5"
MEDIA_KIT_LIBS = "media_kit_libs_android_video-1.3.8"

PDFIUM_MARK = "Future<void> _downloadPdfium({"
PDFIUM_NEXT = "final class _PdfiumTarget {"

PDFIUM_REPLACEMENT = '''Future<void> _downloadPdfium({
  required Uri outputFile,
  required _PdfiumTarget target,
  required String pdfiumRelease,
}) async {
  final output = File.fromUri(outputFile);
  if (await output.exists()) return;
  // F-Droid: copy the PDFium library built from source instead of downloading.
  // The path is written here because Flutter runs build hooks with a filtered
  // environment, so a variable would not arrive.
  final local = File(r'@PDFIUM_SO@');
  if (!local.existsSync()) {
    throw Exception('PDFium built from source not found: ${local.path}');
  }
  await output.parent.create(recursive: true);
  await output.writeAsBytes(await local.readAsBytes());
}

'''

GRADLE_START = "task downloadDependencies(type: Exec) {"
GRADLE_END = "assemble.dependsOn(downloadDependencies)"
GRADLE_REPLACEMENT = (
    "// F-Droid: downloadDependencies removed; libmpv is built from source.\n"
)


def fail(message: str) -> None:
    raise SystemExit(f"fdroid_hooks: {message}")


def read(path: Path) -> str:
    if not path.is_file():
        fail(f"missing {path}")
    return path.read_text(encoding="utf-8")


def write_atomic(path: Path, text: str) -> None:
    """Replaces the file in one step, keeping its mode: never half written."""
    mode = path.stat().st_mode
    temp = path.with_name(path.name + ".fdroid-tmp")
    temp.write_text(text, encoding="utf-8")
    os.chmod(temp, mode)
    os.replace(temp, path)


def sub(text: str, pattern: str, new: str, path: Path, count: int = 1) -> str:
    """Replaces a regular expression that must match exactly `count` times."""
    result, found = re.subn(pattern, lambda _: new, text, flags=re.M | re.S)
    if found != count:
        fail(
            f"{path}: expected {count} match(es) of {pattern!r}, found {found}; "
            "upstream changed, update the hook and its pin"
        )
    return result


def forbid(text: str, pattern: str, path: Path) -> None:
    """The result check: nothing that matches may be left."""
    if re.search(pattern, text, flags=re.M):
        fail(f"{path}: {pattern!r} is still there after patching")


def require_fdroid_build() -> None:
    if os.environ.get("AIRCLONE_FDROID") != "1":
        print(
            "fdroid_hooks: AIRCLONE_FDROID=1 is not set; "
            "not an F-Droid build, nothing changed"
        )
        sys.exit(0)


PDFIUM_LINE = r"final local = File\(r'[^']*'\);"


def patch_pdfium_hook(pub_cache: Path, pdfium_so: str) -> None:
    path = pub_cache / "hosted" / "pub.dev" / PDFIUM_DART / "hook" / "build.dart"
    text = read(path)
    if not os.path.isabs(pdfium_so) or "'" in pdfium_so:
        fail("--pdfium-so must be an absolute path without quotes")
    if re.search(PDFIUM_LINE, text):
        text = sub(text, PDFIUM_LINE, f"final local = File(r'{pdfium_so}');", path)
        # an earlier run patched it: the whole function must still be ours
        if PDFIUM_REPLACEMENT.replace("@PDFIUM_SO@", pdfium_so) not in text:
            fail(f"{path} was changed after it was patched; start from a clean cache")
    else:
        if text.count(PDFIUM_MARK) != 1 or text.count(PDFIUM_NEXT) != 1:
            fail(f"{path} does not have the expected {PDFIUM_DART} shape")
        start, end = text.index(PDFIUM_MARK), text.index(PDFIUM_NEXT)
        if end < start:
            fail(f"{path} does not have the expected {PDFIUM_DART} shape")
        replacement = PDFIUM_REPLACEMENT.replace("@PDFIUM_SO@", pdfium_so)
        text = text[:start] + replacement + text[end:]
    forbid(text, r"http\.Client|bblanchon/pdfium-binaries/releases", path)
    write_atomic(path, text)
    print(f"fdroid_hooks: patched {path}")


def patch_media_kit_gradle(pub_cache: Path) -> None:
    path = (
        pub_cache / "hosted" / "pub.dev" / MEDIA_KIT_LIBS / "android" / "build.gradle"
    )
    text = read(path)
    done = GRADLE_START not in text and "downloadDependencies removed" in text
    if not done:
        if text.count(GRADLE_START) != 1 or text.count(GRADLE_END) != 1:
            fail(f"{path} does not have the expected {MEDIA_KIT_LIBS} shape")
        start, end = text.index(GRADLE_START), text.index(GRADLE_END)
        if end < start:
            fail(f"{path} does not have the expected {MEDIA_KIT_LIBS} shape")
        text = text[:start] + GRADLE_REPLACEMENT + text[end + len(GRADLE_END):]
    forbid(text, r"downloadDependencies\b(?! removed)|libmpv-android-video-build/releases", path)
    if text.count(GRADLE_REPLACEMENT) != 1:
        fail(f"{path}: the line that replaced downloadDependencies is not there once")
    forbid(text, r"\btype:\s*Exec\b|\bcommandLine\b|openStream", path)
    if not done:
        write_atomic(path, text)
    print(f"fdroid_hooks: patched {path}")


ABI_TO_LIBMPV = {
    "arm64": "arm64",
    "armeabi-v7a": "armv7l",
    "x86_64": "x86_64",
}
ABI_TO_PREFIX = {
    "arm64": "arm64-v8a",
    "armeabi-v7a": "armeabi-v7a",
    "x86_64": "x86_64",
}


# What PDFium's build script would otherwise take from a moving branch. PDFium's
# own DEPS file, at this commit, fixes everything that gclient fetches.
PDFIUM_COMMIT = "9e5d491ff73630b6a423689698290650050e7b3f"  # chromium/7811
DEPOT_TOOLS_COMMIT = "f16280dcfa3b87960a46ddd57f019f0f6a66c683"
PINNED_MARK = "# F-Droid: pinned"


def require(text: str, line: str, path: Path) -> None:
    """The result check: the line must be there exactly once."""
    found = [x.strip() for x in text.splitlines()].count(line)
    if found != 1:
        fail(f"{path}: expected the line {line!r} once, found it {found} times")


def check_pdfium_steps(install: str, checkout: str, extras: str, steps: Path) -> None:
    path = steps / "01-install.sh"
    forbid(install, r"^[ \t]*sudo |android-ndk-", path)
    require(install, f'git -C "$DepotTools_DIR" checkout -q {DEPOT_TOOLS_COMMIT}', path)
    require(install, '"$DepotTools_DIR/ensure_bootstrap"', path)
    path = steps / "02-checkout.sh"
    require(checkout, "export DEPOT_TOOLS_UPDATE=0", path)
    require(checkout, f'gclient sync -r "{PDFIUM_COMMIT}" --no-history --shallow', path)
    if len(re.findall(r"^[ \t]*gclient sync\b", checkout, flags=re.M)) != 1:
        fail(f"{path}: there must be exactly one 'gclient sync'")
    require(
        checkout,
        'sed -i "s|  sys.exit(main())|  sys.exit(0)|g" pdfium/build/install-build-deps.py',
        path,
    )
    require(extras, "export DEPOT_TOOLS_UPDATE=0", steps / "04-install-extras.sh")


def patch_pdfium_steps(pdfium_dir: Path) -> None:
    steps = pdfium_dir / "steps"
    install = steps / "01-install.sh"
    checkout = steps / "02-checkout.sh"
    extras = steps / "04-install-extras.sh"
    test = steps / "09-test.sh"
    texts = {p: read(p) for p in (install, checkout, extras, test)}

    text = texts[install]
    if PINNED_MARK not in text:
        text = re.sub(r"^([ \t]*)sudo ", r"\1echo ", text, flags=re.M)
        text = sub(
            text,
            r'^  git clone "\$DepotTools_URL" "\$DepotTools_DIR"\n',
            '  git clone "$DepotTools_URL" "$DepotTools_DIR"\n'
            f"  {PINNED_MARK}\n"
            f'  git -C "$DepotTools_DIR" checkout -q {DEPOT_TOOLS_COMMIT}\n'
            '  "$DepotTools_DIR/ensure_bootstrap"\n',
            install,
        )
        # Google's NDK zip is only used for the example program in 09-test.
        text = sub(
            text,
            r'^    ANDROID_NDK_VERSION="r25c"\n.*?prebuilt/linux-x86_64/bin" >> "\$PATH_FILE"\n',
            "",
            install,
        )
    texts[install] = text

    for path in (checkout, extras):
        text = texts[path]
        if PINNED_MARK not in text:
            # without this, depot_tools updates itself and leaves the pin
            text = sub(
                text,
                r"^#!/bin/bash -eux\n",
                f"#!/bin/bash -eux\n{PINNED_MARK}\nexport DEPOT_TOOLS_UPDATE=0\n",
                path,
            )
            if path == checkout:
                text = sub(
                    text,
                    r'gclient sync -r "origin/\$\{PDFium_BRANCH:-main\}"',
                    f'gclient sync -r "{PDFIUM_COMMIT}"',
                    path,
                )
                text = text.rstrip("\n") + (
                    '\nsed -i "s|  sys.exit(main())|  sys.exit(0)|g" '
                    "pdfium/build/install-build-deps.py\n"
                )
        texts[path] = text

    texts[test] = ""
    check_pdfium_steps(texts[install], texts[checkout], texts[extras], steps)
    for path, text in texts.items():
        write_atomic(path, text)
        print(f"fdroid_hooks: patched {path}")


# The sources libmpv is built from: folder, address, tag, commit. A tag that
# moved fails the build. Sources the default flavour does not build are not
# fetched at all.
LIBMPV_SOURCES = (
    ("mbedtls", "https://github.com/Mbed-TLS/mbedtls.git", "v3.4.0",
     "1873d3bfc2da771672bd8e7e8f41f57e0af77f33"),
    ("dav1d", "https://code.videolan.org/videolan/dav1d.git", "1.2.0",
     "676a864a11af2c0522e1f992e770589543894686"),
    ("libxml2", "https://gitlab.gnome.org/GNOME/libxml2.git", "v2.10.3",
     "f507d167f1755b7eaea09fb1a44d29aab828b6d1"),
    ("ffmpeg", "https://github.com/FFmpeg/FFmpeg.git", "n6.0",
     "ea3d24bbe3c58b171e55fe2151fc7ffaca3ab3d2"),
    ("freetype", "https://gitlab.freedesktop.org/freetype/freetype.git",
     "VER-2-13-0", "de8b92dd7ec634e9e2b25ef534c54a3537555c11"),
    ("fribidi", "https://github.com/fribidi/fribidi.git", "v1.0.12",
     "6428d8469e536bcbb6e12c7b79ba6659371c435a"),
    ("harfbuzz", "https://github.com/harfbuzz/harfbuzz.git", "7.2.0",
     "a321c4fee56b15247c10f9aa3db7e7ccb3b8173b"),
    ("libass", "https://github.com/libass/libass.git", "0.17.1",
     "e8ad72accd3a84268275a9385beb701c9284e5b3"),
)
MPV_COMMIT = "78d43740f52db817d98bcf24fb30a76ab6fa13ff"
HELPER_COMMIT = "42054e5d479f39ccbb0ae604862e2bcaf59b74c2"


def pinned_deps() -> str:
    lines = [
        "#!/bin/bash -e",
        "# F-Droid: written by Airclone's tool/fdroid_hooks.py",
        "mkdir -p deps && cd deps",
        'pin() { test "$(git -C "$1" rev-parse HEAD)" = "$2" || '
        '{ echo "wrong commit in $1"; exit 1; }; }',
    ]
    for name, url, tag, commit in LIBMPV_SOURCES:
        lines.append(
            f"[ -d {name} ] || git clone --depth 1 --recursive "
            f"--branch {tag} {url} {name}"
        )
        lines.append(f"pin {name} {commit}")
    for name, url, commit in (
        ("mpv", "https://github.com/mpv-player/mpv.git", MPV_COMMIT),
        (
            "media-kit-android-helper",
            "https://github.com/media-kit/media-kit-android-helper.git",
            HELPER_COMMIT,
        ),
    ):
        lines.append(f"[ -d {name} ] || git clone {url} {name}")
        lines.append(f"git -C {name} reset -q --hard {commit}")
        lines.append(f"pin {name} {commit}")
    lines += [
        "mkdir -p shaderc  # shaderc's sources come with the NDK",
        "# pin the helper NDK to the one installed for this build",
        'sed -i -e "/compileSdk 35/a\\    ndkVersion \'25.2.9519653\'" '
        "media-kit-android-helper/app/build.gradle",
        "cd ..",
        "",
    ]
    return "\n".join(lines)


PINNED_DEPS = pinned_deps()


def check_libmpv_versions(depinfo: Path) -> None:
    text = depinfo.read_text(encoding="utf-8")
    for line in (
        "v_mbedtls=3.4.0", "v_dav1d=1.2.0", "v_libxml2=2.10.3",
        "v_ffmpeg=6.0", "v_freetype=2-13-0", "v_fribidi=1.0.12",
        "v_harfbuzz=7.2.0", "v_libass=0.17.1", f"v_mpv={MPV_COMMIT}",
    ):
        if line not in text.split():
            raise SystemExit(
                f"fdroid_hooks: {depinfo} no longer says {line}; update the pins"
            )


LIBMPV_MARK = "# F-Droid: patched"
LIBMPV_HEADER = f"#!/bin/bash\nset -e\n{LIBMPV_MARK}: keep deps and prefix, one ABI\n"


def check_libmpv_result(texts: dict, scripts: Path, abi: str) -> None:
    """What must hold in every patched libmpv file, on a first run and later."""
    build_sh = scripts / "build.sh"
    bundle_sh = scripts / "bundle_default.sh"
    download_sh = scripts / "download.sh"
    deps_sh = scripts / "include" / "download-deps.sh"
    mpv_sh = scripts / "scripts" / "mpv.sh"
    prefix = ABI_TO_PREFIX[abi]

    text = texts[build_sh]
    forbid(text, r"\bsudo\b|download-sdk", build_sh)
    require(text, f"archs=({ABI_TO_LIBMPV[abi]})", build_sh)

    text = texts[download_sh]
    forbid(text, r"download-sdk|\bsudo\b|\bwget\b|\bcurl\b|sdkmanager", download_sh)
    require(text, "./include/download-deps.sh", download_sh)

    if texts[mpv_sh].count("-Dbuild-date=false") != 1:
        fail(f"{mpv_sh}: -Dbuild-date=false is not there once")

    if texts[deps_sh] != PINNED_DEPS:
        fail(f"{deps_sh} is not the pinned list of sources")

    text = texts[bundle_sh]
    if not text.startswith(LIBMPV_HEADER):
        fail(f"{bundle_sh}: the F-Droid header is not at the top")
    forbid(
        text,
        r"\bsudo\b|llvm-strip|gradlew|\brm |download-sdk|\bwget\b|\bcurl\b|sdkmanager",
        bundle_sh,
    )
    require(text, "gradle assembleRelease", bundle_sh)
    copies = re.findall(r"^cp \.\./\.\./prefix/([^/]+)/", text, flags=re.M)
    zips = re.findall(r"^zip -r default-(\S+)\.jar", text, flags=re.M)
    if copies != [prefix] or zips != [prefix]:
        fail(f"{bundle_sh}: copy and zip lines must be for {prefix} only")


def patch_libmpv_scripts(libmpv_dir: Path, abi: str) -> None:
    if abi not in ABI_TO_LIBMPV:
        fail(f"unsupported ABI {abi}")
    scripts = libmpv_dir / "buildscripts"
    build_sh = scripts / "build.sh"
    bundle_sh = scripts / "bundle_default.sh"
    download_sh = scripts / "download.sh"
    deps_sh = scripts / "include" / "download-deps.sh"
    mpv_sh = scripts / "scripts" / "mpv.sh"
    texts = {p: read(p) for p in (build_sh, bundle_sh, download_sh, deps_sh, mpv_sh)}
    check_libmpv_versions(scripts / "include" / "depinfo.sh")
    paths = (build_sh, download_sh, mpv_sh, deps_sh, bundle_sh)
    if LIBMPV_MARK in texts[bundle_sh]:
        # an earlier run patched it: every file must still hold its result
        check_libmpv_result(texts, scripts, abi)
        print(f"fdroid_hooks: {scripts} already patched and checked")
        return

    text = sub(
        texts[build_sh],
        r"^archs=\([^)\n]*\)$",
        f"archs=({ABI_TO_LIBMPV[abi]})",
        build_sh,
    )
    text = sub(text, r"sudo chmod \+x \$BUILDSCRIPT", "chmod +x $BUILDSCRIPT", build_sh)
    forbid(text, r"\bsudo\b", build_sh)
    texts[build_sh] = text

    text = sub(texts[download_sh], r"^\./include/download-sdk\.sh\n", "", download_sh)
    forbid(text, r"download-sdk", download_sh)
    texts[download_sh] = text

    # no compile time inside libmpv, so two builds give the same file
    texts[mpv_sh] = sub(
        texts[mpv_sh], r"-Dgpl=false", "-Dbuild-date=false -Dgpl=false", mpv_sh
    )

    prefix = ABI_TO_PREFIX[abi]
    # upstream has no first "#!" line, and runs on after a failed command
    if texts[bundle_sh].startswith("#!"):
        fail(f"{bundle_sh} now has its own first line; check it and update the hook")
    text = LIBMPV_HEADER + texts[bundle_sh]
    for name in ("deps", "prefix"):
        text = sub(
            text,
            rf'^if \[ ! -f "{name}" \]; then\n[^\n]*\nfi\n',
            "",
            bundle_sh,
        )
    text = sub(text, r'^if \[ ! -f "scripts/ffmpeg" \]; then\n[^\n]*\nfi\n', "", bundle_sh)
    # F-Droid's "gradle" downloads and checks the version the wrapper names
    text = sub(text, r"sudo chmod \+x gradlew", "true", bundle_sh)
    text = sub(text, r"\./gradlew assembleRelease", "gradle assembleRelease", bundle_sh)
    text = sub(
        text,
        r"^\./sdk/android-sdk-linux/ndk/[^\n]*llvm-strip[^\n]*\n(?:\./sdk/[^\n]*llvm-strip[^\n]*\n){3}",
        "",
        bundle_sh,
    )
    # keep only the copy and zip lines for this ABI
    lines, kept = [], {"cp": 0, "zip": 0}
    for line in text.splitlines(keepends=True):
        if line.startswith("cp ../../prefix/"):
            if f"prefix/{prefix}/" not in line:
                continue
            kept["cp"] += 1
        if line.startswith("zip -r default-"):
            if f"default-{prefix}.jar" not in line:
                continue
            kept["zip"] += 1
        lines.append(line)
    if kept != {"cp": 1, "zip": 1}:
        fail(f"{bundle_sh}: copy and zip lines for {prefix} not found: {kept}")
    texts[bundle_sh] = "".join(lines)
    texts[deps_sh] = PINNED_DEPS
    check_libmpv_result(texts, scripts, abi)

    # bundle_default.sh carries the mark, so it is written last
    for path in paths:
        write_atomic(path, texts[path])
        print(f"fdroid_hooks: patched {path}")


LOGO_PNG_ENTRY = r"^    - assets/service_logos/png/\n"
LOGO_SVG_ENTRY = (
    r"^    - path: assets/service_logos/svg/\n"
    r"      transformers:\n"
    r"        - package: vector_graphics_compiler\n"
)


def strip_service_logos(app_dir: Path) -> None:
    """Removes the logos and their two pubspec entries.

    The app's own tests load every logo, so run them on the unmodified tree, not
    on the tree after this step.
    """
    assets = app_dir / "assets" / "service_logos"
    dirs = [assets / "png", assets / "svg"]
    pubspec = app_dir / "pubspec.yaml"
    text = read(pubspec)
    present = [d.is_dir() for d in dirs]
    listed = "assets/service_logos/png/" in text or "assets/service_logos/svg/" in text
    if not listed and not any(present):
        print("fdroid_hooks: service logos already stripped")
        return
    if not all(present) or not listed:
        fail(
            f"service logos are half removed (folders {present}, listed {listed}); "
            "start from a clean tree"
        )
    text = sub(text, LOGO_PNG_ENTRY, "", pubspec)
    text = sub(text, LOGO_SVG_ENTRY, "", pubspec)
    forbid(text, r"^\s*- (path: )?assets/service_logos/(png|svg)/", pubspec)
    write_atomic(pubspec, text)
    for target in dirs:
        shutil.rmtree(target)
        print(f"fdroid_hooks: removed {target}")


GRADLE_NO_DEPINFO = """
// F-Droid: no Google "dependency metadata" signing block in the APK.
android {
    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }
}
"""


def disable_dependency_metadata(app_dir: Path) -> None:
    path = app_dir / "android" / "app" / "build.gradle.kts"
    text = read(path)
    if GRADLE_NO_DEPINFO in text and text.count("dependenciesInfo") == 1:
        print(f"fdroid_hooks: {path} already patched")
        return
    if "dependenciesInfo" in text:
        fail(f"{path} has its own dependenciesInfo block; check it and update the hook")
    write_atomic(path, text + GRADLE_NO_DEPINFO)
    print(f"fdroid_hooks: patched {path}")


def strip_play(app_dir: Path) -> None:
    """Cuts every PLAY-BEGIN..PLAY-END block and src/play out of the tree."""
    path = app_dir / "android" / "app" / "build.gradle.kts"
    text = read(path)
    cut, count = re.subn(
        r"(?ms)^[ \t]*// PLAY-BEGIN.*?^[ \t]*// PLAY-END[^\n]*\n", "", text)
    if count:
        write_atomic(path, cut)
    if "com.google.android.play" in cut or "PLAY-BEGIN" in cut or "PLAY-END" in cut:
        fail(f"{path} still has the Play library or a broken PLAY block")
    shutil.rmtree(app_dir / "android" / "app" / "src" / "play", ignore_errors=True)
    print(f"fdroid_hooks: removed the Play library from {path} ({count} blocks)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["prepare"])
    parser.add_argument("--pub-cache", required=True)
    parser.add_argument("--app-dir", default="")
    parser.add_argument("--pdfium-so", required=True,
                        help="libpdfium.so built from source (may not exist yet)")
    parser.add_argument("--pdfium-dir", default="")
    parser.add_argument("--libmpv-dir", default="")
    parser.add_argument("--abi", default="")
    args = parser.parse_args()
    require_fdroid_build()
    root = Path(__file__).resolve().parent.parent
    app_dir = Path(args.app_dir) if args.app_dir else root / "app"
    pub_cache = Path(args.pub_cache)
    patch_pdfium_hook(pub_cache, args.pdfium_so)
    patch_media_kit_gradle(pub_cache)
    strip_service_logos(app_dir)
    disable_dependency_metadata(app_dir)
    strip_play(app_dir)
    if args.pdfium_dir:
        patch_pdfium_steps(Path(args.pdfium_dir))
    if args.libmpv_dir:
        if not args.abi:
            raise SystemExit("fdroid_hooks: --libmpv-dir needs --abi")
        patch_libmpv_scripts(Path(args.libmpv_dir), args.abi)


if __name__ == "__main__":
    main()
