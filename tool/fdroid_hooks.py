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
  * removes the cloud service logo assets, which are trademarks of their
    owners and not under Airclone's license (the app falls back to its own
    cloud icon), and drops their entries from app/pubspec.yaml.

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


def require_fdroid_build() -> None:
    if os.environ.get("AIRCLONE_FDROID") != "1":
        print(
            "fdroid_hooks: AIRCLONE_FDROID=1 is not set; "
            "not an F-Droid build, nothing changed"
        )
        sys.exit(0)


PDFIUM_LINE = re.compile(r"final local = File\(r'[^']*'\);")


def patch_pdfium_hook(pub_cache: Path, pdfium_so: str) -> None:
    path = pub_cache / "hosted" / "pub.dev" / PDFIUM_DART / "hook" / "build.dart"
    if not path.is_file():
        raise SystemExit(f"fdroid_hooks: missing {path}")
    text = path.read_text(encoding="utf-8")
    if not os.path.isabs(pdfium_so) or "'" in pdfium_so:
        raise SystemExit("fdroid_hooks: --pdfium-so must be an absolute path")
    line = f"final local = File(r'{pdfium_so}');"
    if PDFIUM_LINE.search(text):
        path.write_text(PDFIUM_LINE.sub(lambda _: line, text), encoding="utf-8")
        print(f"fdroid_hooks: {path} already patched, library path set")
        return
    start = text.find(PDFIUM_MARK)
    end = text.find(PDFIUM_NEXT)
    if start < 0 or end < start:
        raise SystemExit(
            f"fdroid_hooks: {path} does not have the expected "
            f"{PDFIUM_DART} shape; update the hook and its pin"
        )
    replacement = PDFIUM_REPLACEMENT.replace("@PDFIUM_SO@", pdfium_so)
    text = text[:start] + replacement + text[end:]
    path.write_text(text, encoding="utf-8")
    print(f"fdroid_hooks: patched {path}")


def patch_media_kit_gradle(pub_cache: Path) -> None:
    path = (
        pub_cache
        / "hosted"
        / "pub.dev"
        / MEDIA_KIT_LIBS
        / "android"
        / "build.gradle"
    )
    if not path.is_file():
        raise SystemExit(f"fdroid_hooks: missing {path}")
    text = path.read_text(encoding="utf-8")
    if GRADLE_START not in text and "downloadDependencies removed" in text:
        print(f"fdroid_hooks: {path} already patched")
        return
    start = text.find(GRADLE_START)
    end = text.find(GRADLE_END)
    if start < 0 or end < start:
        raise SystemExit(
            f"fdroid_hooks: {path} does not have the expected "
            f"{MEDIA_KIT_LIBS} shape; update the hook and its pin"
        )
    end += len(GRADLE_END)
    text = text[:start] + GRADLE_REPLACEMENT + text[end:]
    if GRADLE_START in text or GRADLE_END in text:
        raise SystemExit(f"fdroid_hooks: downloadDependencies still in {path}")
    path.write_text(text, encoding="utf-8")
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


def patch_pdfium_steps(pdfium_dir: Path) -> None:
    steps = pdfium_dir / "steps"
    install = steps / "01-install.sh"
    checkout = steps / "02-checkout.sh"
    test = steps / "09-test.sh"
    for path in (install, checkout, test):
        if not path.is_file():
            raise SystemExit(f"fdroid_hooks: missing {path}")
    text = install.read_text(encoding="utf-8")
    new = re.sub(r"^(\s*)sudo ", r"\1echo ", text, flags=re.M)
    if new != text:
        install.write_text(new, encoding="utf-8")
        print(f"fdroid_hooks: patched {install}")
    text = checkout.read_text(encoding="utf-8")
    line = 'sed -i "s|  sys.exit(main())|  sys.exit(0)|g" pdfium/build/install-build-deps.py'
    if line not in text:
        checkout.write_text(text.rstrip("\n") + "\n" + line + "\n", encoding="utf-8")
        print(f"fdroid_hooks: patched {checkout}")
    if test.stat().st_size != 0:
        test.write_text("", encoding="utf-8")
        print(f"fdroid_hooks: emptied {test}")


def patch_libmpv_scripts(libmpv_dir: Path, abi: str) -> None:
    if abi not in ABI_TO_LIBMPV:
        raise SystemExit(f"fdroid_hooks: unsupported ABI {abi}")
    scripts = libmpv_dir / "buildscripts"
    build_sh = scripts / "build.sh"
    bundle_sh = scripts / "bundle_default.sh"
    download_sh = scripts / "download.sh"
    deps_sh = scripts / "include" / "download-deps.sh"
    mpv_sh = scripts / "scripts" / "mpv.sh"
    for path in (build_sh, bundle_sh, download_sh, deps_sh, mpv_sh):
        if not path.is_file():
            raise SystemExit(f"fdroid_hooks: missing {path}")

    text = build_sh.read_text(encoding="utf-8")
    text = re.sub(
        r"^archs=\([^)]*\)$",
        f"archs=({ABI_TO_LIBMPV[abi]})",
        text,
        flags=re.M,
    )
    text = text.replace("\tsudo chmod +x $BUILDSCRIPT", "\tchmod +x $BUILDSCRIPT")
    build_sh.write_text(text, encoding="utf-8")

    text = download_sh.read_text(encoding="utf-8")
    text = text.replace("./include/download-sdk.sh\n", "")
    download_sh.write_text(text, encoding="utf-8")

    # no compile time inside libmpv, so two builds give the same file
    text = mpv_sh.read_text(encoding="utf-8")
    if "-Dbuild-date=false" not in text:
        if "-Dgpl=false" not in text:
            raise SystemExit(f"fdroid_hooks: meson options not found in {mpv_sh}")
        text = text.replace("-Dgpl=false", "-Dbuild-date=false -Dgpl=false", 1)
        mpv_sh.write_text(text, encoding="utf-8")
        print(f"fdroid_hooks: patched {mpv_sh}")

    prefix = ABI_TO_PREFIX[abi]
    text = bundle_sh.read_text(encoding="utf-8")
    if "F-Droid:" not in text:
        if "set -e" not in text:
            text = "#!/bin/bash\nset -e\n# F-Droid: keep deps/prefix, one ABI\n" + text
        else:
            text = "# F-Droid: keep deps/prefix, one ABI\n" + text
        text = re.sub(
            r'if \[ ! -f "deps" \]; then.*?fi\nif \[ ! -f "prefix" \]; then.*?fi\n',
            "",
            text,
            flags=re.S,
        )
        text = re.sub(
            r'if \[ ! -f "scripts/ffmpeg" \]; then.*?fi\n',
            "",
            text,
            flags=re.S,
        )
        text = text.replace("sudo chmod +x gradlew", "chmod +x gradlew")
        text = re.sub(
            r"\./sdk/android-sdk-linux/ndk/[^/]+/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip[^\n]*\n",
            "",
            text,
        )
        # keep only the copy and zip lines for this ABI
        out = []
        for line in text.splitlines(keepends=True):
            if line.strip().startswith("cp ../../prefix/") and f"prefix/{prefix}/" not in line:
                continue
            if line.strip().startswith("zip -r default-") and f"default-{prefix}.jar" not in line:
                continue
            out.append(line)
        text = "".join(out)
        bundle_sh.write_text(text, encoding="utf-8")
        print(f"fdroid_hooks: patched {bundle_sh} for {prefix}")

    text = deps_sh.read_text(encoding="utf-8")
    if "F-Droid:" not in text:
        out = []
        for line in text.splitlines(keepends=True):
            if "fftools-ffi.git" in line or "alexmercerind/media_kit.git" in line:
                continue
            if line.strip() in ("# fftools_ffi", "# media_kit"):
                continue
            out.append(line)
        text = "".join(out)
        needle = (
            "[ ! -d media-kit-android-helper ] && git clone --branch main "
            "https://github.com/media-kit/media-kit-android-helper.git && "
            "cd media-kit-android-helper && git reset --hard "
            "42054e5d479f39ccbb0ae604862e2bcaf59b74c2 && cd ..\n"
        )
        if needle not in text:
            raise SystemExit(f"fdroid_hooks: helper line not found in {deps_sh}")
        text = text.replace(
            needle,
            needle
            + "# F-Droid: pin the helper NDK to the one installed for this build\n"
            + "sed -i -e \"/compileSdk 35/a\\    ndkVersion '25.2.9519653'\" "
            + "media-kit-android-helper/app/build.gradle\n",
        )
        deps_sh.write_text(text, encoding="utf-8")
        print(f"fdroid_hooks: patched {deps_sh}")



def strip_service_logos(app_dir: Path) -> None:
    assets = app_dir / "assets" / "service_logos"
    pubspec = app_dir / "pubspec.yaml"
    text = pubspec.read_text(encoding="utf-8")
    if not assets.is_dir() or "assets/service_logos/png/" not in text:
        if "assets/service_logos/png/" in text:
            raise SystemExit(f"fdroid_hooks: {assets} missing but pubspec lists it")
        print("fdroid_hooks: service logos already stripped")
        return
    for sub in ("png", "svg"):
        target = assets / sub
        if target.exists():
            shutil.rmtree(target)
            print(f"fdroid_hooks: removed {target}")
    lines = text.splitlines(keepends=True)
    out = []
    skip = 0
    removed = 0
    for line in lines:
        if "assets/service_logos/png/" in line:
            skip = 0
            removed += 1
            continue
        if "path: assets/service_logos/svg/" in line:
            skip = 3
            removed += 1
            continue
        if skip:
            # - path: assets/service_logos/svg/
            #     transformers:
            #       - package: vector_graphics_compiler
            if line.lstrip().startswith("transformers:"):
                skip = 2
                continue
            if skip == 2 and line.lstrip().startswith("- package:"):
                skip = 0
                continue
            skip = 0
        out.append(line)
    if removed != 2:
        raise SystemExit(
            f"fdroid_hooks: expected 2 service_logos pubspec entries, "
            f"removed {removed}"
        )
    pubspec.write_text("".join(out), encoding="utf-8")
    print(f"fdroid_hooks: removed service_logos entries from {pubspec}")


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
    text = path.read_text(encoding="utf-8")
    if "dependenciesInfo" in text:
        print(f"fdroid_hooks: {path} already sets dependenciesInfo")
        return
    path.write_text(text + GRADLE_NO_DEPINFO, encoding="utf-8")
    print(f"fdroid_hooks: patched {path}")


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
    if args.pdfium_dir:
        patch_pdfium_steps(Path(args.pdfium_dir))
    if args.libmpv_dir:
        if not args.abi:
            raise SystemExit("fdroid_hooks: --libmpv-dir needs --abi")
        patch_libmpv_scripts(Path(args.libmpv_dir), args.abi)


if __name__ == "__main__":
    main()
