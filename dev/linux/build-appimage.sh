#!/usr/bin/env bash
# Package a built Flutter Linux bundle as an AppImage.
#
# Until v0.8.1 the only Linux artifact was `airclone-linux-x64.tar.gz` — the raw
# Flutter bundle. It runs, but it integrates with nothing: no menu entry, no
# icon, no file associations. You unpack it somewhere and remember where. Every
# other platform gets an installer; Linux got a folder.
#
# Usage (from anywhere):
#   dev/linux/build-appimage.sh [BUNDLE_DIR] [OUTPUT]
#
# Defaults to app/build/linux/x64/release/bundle and Airclone-x86_64.AppImage in
# the repo root. Needs no root: both tools are AppImages fetched to a cache dir.
#
# WHAT MUST BE INSTALLED TO RUN THIS. linuxdeploy copies libraries FROM THE
# BUILD MACHINE, so the machine packaging the AppImage needs the same runtime
# libraries the build needed — libmpv, libsecret-1, libasound2. Without them it
# stops with "Could not find dependency: libsecret-1.so.0" rather than shipping
# an AppImage that is missing one. CI already installs them to build at all.
#
# Testing under WSL: run it with a Linux-only PATH
# (`env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`).
# WSL appends the Windows PATH, linuxdeploy walks every entry, and an unreadable
# one aborts it with a std::filesystem "Permission denied" that looks nothing
# like the real cause.
#
# THE LAYOUT TRAP. A Flutter Linux app finds its assets RELATIVE TO ITS OWN
# BINARY — `data/` and `lib/` must be siblings of the executable, not merged into
# the AppDir's usr/lib. So the whole bundle goes into usr/bin/ intact and
# linuxdeploy is pointed at the executable already sitting there. Flattening the
# bundle produces an AppImage that builds fine and then dies at startup with
# "Failed to load AOT snapshot".
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Built for the HOST architecture: release.yml runs this natively on an x64 and
# an arm64 runner. FLUTTER_ARCH is Flutter's name for it (its build directory),
# ARCH is the AppImage world's (tool and file names).
case "$(uname -m)" in
  x86_64) ARCH=x86_64; FLUTTER_ARCH=x64 ;;
  aarch64|arm64) ARCH=aarch64; FLUTTER_ARCH=arm64 ;;
  *) echo "unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac
BUNDLE="${1:-$REPO/app/build/linux/$FLUTTER_ARCH/release/bundle}"
OUTPUT="${2:-$REPO/Airclone-$ARCH.AppImage}"
PKG="$REPO/app/linux/packaging"
WORK="${APPIMAGE_WORK:-$(mktemp -d)}"
TOOLS="${APPIMAGE_TOOLS:-$HOME/.cache/airclone-appimage-tools}"

# Pinned rather than "continuous": an AppImage that silently changes its runtime
# between releases is the kind of thing that breaks on one distro and nowhere a
# maintainer can see.
LINUXDEPLOY_URL="https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20240109-1/linuxdeploy-$ARCH.AppImage"
APPIMAGETOOL_URL="https://github.com/AppImage/appimagetool/releases/download/1.9.0/appimagetool-$ARCH.AppImage"
# ...and pinned by CONTENT, not just by tag. A release asset on someone else's
# repository can be replaced without the tag moving, and both tools run with
# whatever the release job holds - then build the AppImage users download.
# Hashes taken on 2026-09-29 from the assets at the URLs above (GitHub's API
# publishes no digest for assets this old). Bumping a URL means bumping its hash.
# The aarch64 pair was hashed on 2026-10-10 the same way (the x86_64 linuxdeploy
# was re-hashed alongside as a control and matched the value already here).
case "$ARCH" in
  x86_64)
    LINUXDEPLOY_SHA256="c86d6540f1df31061f02f539a2d3445f8d7f85cc3994eee1e74cd1ac97b76df0"
    APPIMAGETOOL_SHA256="46fdd785094c7f6e545b61afcfb0f3d98d8eab243f644b4b17698c01d06083d1"
    ;;
  aarch64)
    LINUXDEPLOY_SHA256="77d4d5918b5c9c7620dd74465c717ea59e8655eb83410cd86ebd24cec38c4679"
    APPIMAGETOOL_SHA256="04f45ea45b5aa07bb2b071aed9dbf7a5185d3953b11b47358c1311f11ea94a96"
    ;;
esac

say() { printf '\n== %s\n' "$*"; }

[ -x "$BUNDLE/airclone" ] || {
  echo "No Flutter bundle at $BUNDLE — run 'flutter build linux --release' first." >&2
  exit 1
}
[ -x "$BUNDLE/airclone-cli" ] || {
  echo "No console program at $BUNDLE/airclone-cli — build it with 'dart tool/build_cli.dart --out $BUNDLE' first." >&2
  exit 1
}

# appimagetool shells out to desktop-file-validate and refuses to run without it,
# with a message that arrives only AFTER the slow part (staging, and resolving
# the whole libmpv dependency tree) has already succeeded. Say so up front
# instead: it is `desktop-file-utils` on Debian/Ubuntu and Fedora alike.
command -v desktop-file-validate >/dev/null || {
  echo "desktop-file-validate is missing — appimagetool needs it." >&2
  echo "Install it:  sudo apt-get install -y desktop-file-utils" >&2
  exit 1
}

say "Fetching packaging tools"
mkdir -p "$TOOLS"
sha_ok() { # file sha256
  [ -f "$1" ] && [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ]
}
fetch() { # url dest sha256
  if [ -x "$2" ] && sha_ok "$2" "$3"; then
    echo "  cached $(basename "$2")"
    return
  fi
  echo "  downloading $(basename "$2")"
  curl -fsSL --retry 3 -o "$2.part" "$1"
  if ! sha_ok "$2.part" "$3"; then
    echo "SHA-256 mismatch for $1 - refusing to run it." >&2
    echo "  expected $3" >&2
    echo "  got      $(sha256sum "$2.part" | cut -d' ' -f1)" >&2
    rm -f "$2.part"
    exit 1
  fi
  mv -f "$2.part" "$2"
  chmod +x "$2"
}
fetch "$LINUXDEPLOY_URL" "$TOOLS/linuxdeploy" "$LINUXDEPLOY_SHA256"
fetch "$APPIMAGETOOL_URL" "$TOOLS/appimagetool" "$APPIMAGETOOL_SHA256"

# Both tools are themselves AppImages. A CI container (and WSL) often has no
# FUSE, and mounting would fail with a message that reads like a build error, so
# always self-extract instead.
export APPIMAGE_EXTRACT_AND_RUN=1
export ARCH  # set from uname -m above

APPDIR="$WORK/AppDir"
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin"

say "Staging the Flutter bundle"
# -a, and the WHOLE bundle: airclone, data/, lib/ and librclone.so (the
# in-process engine) all keep their relative positions. See the layout trap above.
cp -a "$BUNDLE"/. "$APPDIR/usr/bin/"
chmod +x "$APPDIR/usr/bin/airclone" "$APPDIR/usr/bin/airclone-cli"
# A compiled Dart AOT executable carries its snapshot after the ELF data.
# linuxdeploy runs patchelf over every ELF in the AppDir, and patchelf rewrites
# the file without that trailing snapshot: the result starts as `dartvm` with
# "Usage: dartvm" and no command help. Keep the console program out of the
# AppDir while linuxdeploy and patchelf run, then restore it byte for byte.
CLI_STASH="$WORK/airclone-cli"
mv "$APPDIR/usr/bin/airclone-cli" "$CLI_STASH"
# The rclone engines are hash-listed in engines.json; patchelf rewrites every
# ELF it is given, so keep the current program/library and the whole engines/
# folder out of linuxdeploy's way and put the exact bytes back afterwards.
ENGINE_STASH="$WORK/engine-stash"
rm -rf "${ENGINE_STASH:?}"
mkdir -p "$ENGINE_STASH"
for file in rclone librclone.so; do
  if [ -e "$APPDIR/usr/bin/$file" ]; then
    mv "$APPDIR/usr/bin/$file" "$ENGINE_STASH/$file"
  fi
done
if [ -d "$APPDIR/usr/bin/engines" ]; then
  mv "$APPDIR/usr/bin/engines" "$ENGINE_STASH/engines"
fi
echo "  staged $(du -sh "$APPDIR/usr/bin" | cut -f1)"

say "Installing desktop entry and icons"
# The desktop file is named for the GTK application id (APPLICATION_ID in
# linux/CMakeLists.txt, which my_application.cc passes to g_set_prgname). A
# mismatch here is why a running app sometimes shows a generic cog in the dock
# instead of its own icon: the shell matches the window's class to a .desktop
# file by name.
install -Dm644 "$PKG/com.gigaionllc.airclone.desktop" \
  "$APPDIR/usr/share/applications/com.gigaionllc.airclone.desktop"
for size in 64 128 256 512; do
  install -Dm644 "$PKG/icons/$size.png" \
    "$APPDIR/usr/share/icons/hicolor/${size}x${size}/apps/com.gigaionllc.airclone.png"
done

say "Resolving shared libraries"
# linuxdeploy walks every ELF file in the AppDir and copies what they need,
# honouring the upstream exclude list — glibc, libGL, X11 and friends are
# deliberately NOT bundled, because bundling them is what makes an AppImage fail
# on a machine whose graphics stack differs. What it does bundle is the part a
# distro may genuinely not have: libmpv (media preview) and libsecret (the OS
# credential store), libayatana-appindicator3 (the tray icon, #54; a minimal
# install or a non-Ubuntu distro may lack it), plus their dependency trees.
# linuxdeploy's exclude list treats libjack as a system library, and on a machine
# with JACK installed it is one. Plenty of desktops have no JACK at all, and mpv
# links it rather than dlopen-ing it, so an AppImage without it dies at startup
# on those machines with "libjack.so.0: cannot open shared object file". Bundle
# it when the build host has it.
#
# libasound is deliberately NOT forced in HERE, because anything in usr/lib is on
# the search path and would shadow the host's on every machine. It is handled
# separately, as a conditional last resort — see "Staging a last-resort ALSA"
# below.
EXTRA=()
for lib in libjack.so.0; do
  path="$(ldconfig -p | awk -v n="$lib" '$1 == n { print $NF; exit }')"
  if [ -n "$path" ]; then
    echo "  force-bundling $lib ($path)"
    EXTRA+=(--library "$path")
  else
    echo "  NOTE: $lib is not on this build host, so it will not be bundled"
  fi
done

"$TOOLS/linuxdeploy" \
  --appdir "$APPDIR" \
  --executable "$APPDIR/usr/bin/airclone" \
  --desktop-file "$APPDIR/usr/share/applications/com.gigaionllc.airclone.desktop" \
  --icon-file "$PKG/icons/256.png" \
  --icon-filename com.gigaionllc.airclone \
  "${EXTRA[@]}"

say "Restoring the engines after linuxdeploy"
if [ -d "$ENGINE_STASH/engines" ]; then
  mv "$ENGINE_STASH/engines" "$APPDIR/usr/bin/engines"
fi
for file in rclone librclone.so; do
  if [ -e "$ENGINE_STASH/$file" ]; then
    mv "$ENGINE_STASH/$file" "$APPDIR/usr/bin/$file"
  fi
done
rm -rf "${ENGINE_STASH:?}"
echo "  engine files are untouched beside the app"

say "Letting newer system copies win over the bundled ones"
# THE CLASS OF BUG. linuxdeploy bundles every library the app links, and puts
# them in usr/lib, which is searched before the system's. Most are harmless. The
# ones that are not are the libraries a SYSTEM plugin or driver also links, and
# loads into our process: Mesa's EGL driver, the ALSA PipeWire plugin, PipeWire's
# own modules, GVfs and the GIO modules, gdk-pixbuf's SVG loader. Each was built
# against the system's copy of that library, and resolves it through OURS, which
# is the Ubuntu 24.04 build host's and older on any newer distro. The plugin then
# fails to load, or loads and misbehaves.
#
#  - #38: our libwayland-client (1.22) lacked symbols Arch's Mesa 26.2 needs, so
#    the EGL driver failed and the AppImage aborted at startup.
#  - After that, on Arch: the video player froze, and the log showed the ALSA
#    PipeWire plugin failing against our libpipewire (1.0). A scan across Arch,
#    Fedora and Debian 13 (dev/linux/check-shadowing.py) found 35 to 55 system
#    plugins per distro unable to load, all through libpipewire, GLib or
#    librsvg. On Ubuntu 24.04 it found none.
#
# THE RULE. These libraries stay bundled, for compatibility, but leave usr/lib
# for usr/lib/prefer-system/<soname>/, and AppRun chooses per library at run
# time: the NEWER of the system's copy and ours. Shared-library ABIs only grow
# within a soname, so the newer one serves our app and the system's plugins
# both. On a newer distro that is the system's (the fix); on Ubuntu 24.04 the
# versions are equal and the system's is used, which changes nothing there; on a
# system with an older copy, or none, it is ours.
#
# WHICH LIBRARIES: the seeds below, plus every bundled library in their
# dependency closure (dev/linux/prefer-system-groups.py). The closure is not
# optional. The first version of this moved GTK alone, and on Arch, Fedora and
# Debian the system's GTK pulled in the system's libpangoft2 beside our older
# libpango: "undefined symbol: pango_font_description_set_features", and the
# AppImage did not start. A system library is built against the system's
# copies of what it links, so those must follow the same rule. With the whole
# closure deciding per library, a newer system library always gets its own
# dependencies, and ours is only ever used where the system's is older or
# absent, which our newer copy satisfies. GTK itself is not a seed: nothing a
# system plugin loads links it, and it works with newer Pango and GLib.
#
# PER LIBRARY, not per family, so one missing package cannot drag our older
# copies back in for everything else. Debian packages libwayland-client, -egl
# and -cursor separately, for one: lacking -cursor must not bring our -client.
#
# Each directory records its library's version in `version`, because
# linuxdeploy copies a library under its soname and the version would be lost.
# Each moved library's RUNPATH gains usr/lib, so when ours IS used it still
# finds the bundled libraries it depends on.
command -v patchelf >/dev/null || { echo "patchelf is needed to package the AppImage." >&2; exit 1; }
PREFER="$APPDIR/usr/lib/prefer-system"
mkdir -p "$PREFER"
SEEDS="libwayland-client.so.0 libwayland-egl.so.1 libwayland-cursor.so.0
  libpipewire-0.3.so.0 libjack.so.0
  libglib-2.0.so.0 libgobject-2.0.so.0 libgio-2.0.so.0 libgmodule-2.0.so.0 libgthread-2.0.so.0
  librsvg-2.so.2
  libva.so.2 libva-drm.so.2 libva-x11.so.2 libva-wayland.so.2 libvdpau.so.1 libvulkan.so.1"
# shellcheck disable=SC2086
MOVE="$(python3 "$(dirname "$0")/prefer-system-groups.py" "$APPDIR/usr/lib" $SEEDS)"
[ -n "$MOVE" ] || { echo "no prefer-system libraries found; the bundle looks wrong" >&2; exit 1; }
for name in $MOVE; do
  dir="$PREFER/$name"
  mkdir -p "$dir"
  mv "$APPDIR/usr/lib/$name" "$dir/"
  patchelf --set-rpath '$ORIGIN/../..' "$dir/$name"
  # libglib-2.0.so.0 -> /usr/lib/.../libglib-2.0.so.0.8000.0 -> 8000.0. A name
  # that carries no version records nothing, and AppRun then keeps the
  # system's copy whenever there is one: the safe guess.
  host="$(ldconfig -p | awk -v n="$name" '$1 == n && /x86-64|AArch64/ { print $NF; exit }')"
  real="$(basename "$(readlink -f "$host")")"
  ver="${real#"$name".}"
  case "$ver" in [0-9]*) ;; *) ver="" ;; esac
  echo "$ver" > "$dir/version"
done
echo "  $(echo "$MOVE" | wc -l) libraries prefer a newer system copy: $(echo $MOVE)"

say "Staging a last-resort ALSA"
# libasound is the one library that must NOT be bundled the ordinary way, and
# must still be available if the machine has none.
#
# Why not the ordinary way: DT_RUNPATH is searched BEFORE ld.so.cache, so a copy
# in usr/lib would shadow the host's on EVERY machine, not just one missing it.
# That breaks working systems, because ALSA loads plugin modules from host paths
# (/usr/lib/<triplet>/alsa-lib, /usr/share/alsa/alsa.conf) and the route to
# PipeWire/PulseAudio *is* one of those plugins. Our build-host copy would look
# for them where Ubuntu puts them and find nothing on a Fedora or an Arch.
#
# Why have it at all: without libasound the app does not degrade, it does not
# start — the dynamic linker refuses before main(), so someone who only wanted to
# copy files gets nothing. Slim containers and WSL really are like this.
#
# So: keep it OUT of the search path, in usr/lib/fallback, and let AppRun add
# that directory only when the system has no libasound at all. On such a machine
# audio was never going to work anyway; the point is that the app runs.
FALLBACK="$APPDIR/usr/lib/fallback"
mkdir -p "$FALLBACK"
alsa="$(ldconfig -p | awk '$1 == "libasound.so.2" { print $NF; exit }')"
if [ -n "$alsa" ]; then
  cp -L "$alsa" "$FALLBACK/libasound.so.2"
  echo "  staged $(basename "$alsa") as a fallback only"
else
  echo "  NOTE: the build host has no libasound either — no fallback staged"
fi

say "Staging a last-resort OpenGL ES"
# libGLESv2 follows the ALSA reasoning above, with one more reason to be careful.
#
# The reported failure: `--webui` on WSL aborted with "Couldn't open
# libGLESv2.so.2". That machine HAD a working EGL - libEGL loaded and Mesa warned
# about DRI3 - and was missing only this one library. Flutter's engine loads it
# through libepoxy, which aborts the process when it cannot.
#
# Why not bundle it normally: on Linux libGLESv2 is a libglvnd DISPATCH library.
# It draws nothing; it forwards every call to whichever vendor driver is
# installed - Mesa, or NVIDIA's proprietary one. A copy in usr/lib would sit
# ahead of the host's on EVERY machine and could take a working NVIDIA desktop's
# GPU away from it. The exclusion of GL from the bundle above is right.
#
# Why a fallback is still safe: it goes in usr/lib/fallback-gles, which AppRun
# adds to the search path only when the host has NO libGLESv2 at all. A host with
# one never sees ours. And it is its OWN directory, not usr/lib/fallback: sharing
# with ALSA would mean an NVIDIA machine that merely lacks libasound gets our
# libGLESv2 dragged in ahead of its own driver.
#
# What it cannot do: a dispatch library with no vendor behind it has nothing to
# forward to. AppRun therefore only uses it when an EGL vendor IS present, and
# otherwise leaves the runner to print what to install - which is the honest
# outcome on a machine with no graphics stack at all.
GLES_FALLBACK="$APPDIR/usr/lib/fallback-gles"
mkdir -p "$GLES_FALLBACK"
gles="$(ldconfig -p | awk '$1 == "libGLESv2.so.2" { print $NF; exit }')"
if [ -z "$gles" ]; then
  # FATAL, unlike ALSA's note. This fallback was added on purpose for a reported
  # failure, and the release build host installs libgles2 (via libgtk-3-dev ->
  # libepoxy-dev). Silently shipping without it is how a fix quietly regresses.
  echo "libGLESv2.so.2 is not on this build host - cannot stage the GLES fallback." >&2
  exit 1
fi
cp -L "$gles" "$GLES_FALLBACK/libGLESv2.so.2"
echo "  staged $(basename "$gles") as a fallback only"

# linuxdeploy leaves AppRun as a SYMLINK straight to the executable, which means
# nothing can be decided at launch. Replace it with a launcher that can.
#
# rm FIRST, and this is not tidiness: `cat >` follows a symlink and writes
# THROUGH it. Without the rm, the launcher below overwrites usr/bin/airclone —
# the actual Flutter binary — while AppRun stays a symlink pointing at it. The
# AppImage then builds, passes a file-exists check, and dies at startup looking
# for usr/bin/usr/bin/airclone.
rm -f "$APPDIR/AppRun"
cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
# Airclone AppImage launcher.
HERE="$(dirname "$(readlink -f "$0")")"

# Run the console program when this launcher is called under its name, when
# the AppImage itself was renamed to it, or when airclone-cli is the first
# argument (the AppImage is one file: ./Airclone-x86_64.AppImage airclone-cli ls
# ...). Its own path is beside the app so it can start Airclone when needed.
# `--assistant-host` is always for the app, even when this launcher or the
# AppImage file is called airclone-cli: HostLauncher starts the AppImage file
# itself so the hidden app gets its own mount. It goes on below like a start with
# a window, because it needs the same libraries.
if [ "${1:-}" != "--assistant-host" ]; then
  case "${0##*/}" in
    airclone-cli)
      exec "$HERE/usr/bin/airclone-cli" "$@"
      ;;
  esac
  case "${APPIMAGE:-}" in
    */airclone-cli|airclone-cli)
      exec "$HERE/usr/bin/airclone-cli" "$@"
      ;;
  esac
  if [ "${1:-}" = "airclone-cli" ]; then
    shift
    exec "$HERE/usr/bin/airclone-cli" "$@"
  fi
fi

# ldconfig lives in /sbin on most distros and is not always on a user's PATH,
# so try both. Read ONCE: both checks below use it.
LIBS="$({ /sbin/ldconfig -p 2>/dev/null || ldconfig -p 2>/dev/null; })"

# If ldconfig could not be run at all, assume the system has everything. That is
# the safe guess in both cases: shadowing a working library is worse than failing
# to start on a machine that genuinely lacks one.
if [ -n "$LIBS" ]; then
  # Use the bundled ALSA ONLY when the system has none.
  if ! printf '%s\n' "$LIBS" | grep -q 'libasound\.so\.2'; then
    export LD_LIBRARY_PATH="$HERE/usr/lib/fallback${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi

  # Per library, the NEWER of the system's copy and ours. Loading our older
  # copy ahead of a newer system's is the class of bug that broke the AppImage
  # on newer distros (#38, #42): the system's plugins need what their own
  # version has. Ours is used when the system's is older or absent. See
  # build-appimage.sh, "Letting newer system copies win over the bundled ones".
  for dir in "$HERE"/usr/lib/prefer-system/*/; do
    [ -d "$dir" ] || continue
    so="$(basename "$dir")"
    ours="$(cat "$dir/version" 2>/dev/null)"
    sys="$(printf '%s\n' "$LIBS" | awk -v n="$so" '$1 == n && /x86-64|AArch64/ { print $NF; exit }')"
    [ -n "$sys" ] || sys="$(printf '%s\n' "$LIBS" | awk -v n="$so" '$1 == n { print $NF; exit }')"
    use_ours=0
    if [ -z "$sys" ]; then
      use_ours=1
    elif [ -n "$ours" ]; then
      sysver="$(basename "$(readlink -f "$sys")")"
      sysver="${sysver#"$so".}"
      # Ours only when strictly newer: equal versions keep the system's. An
      # unreadable system version also keeps the system's, the safe guess:
      # shadowing a working library is worse than lacking a newer one.
      case "$sysver" in [0-9]*) ;; *) sysver="" ;; esac
      newest="$(printf '%s\n%s\n' "$sysver" "$ours" | sort -V 2>/dev/null | tail -n 1)"
      if [ -n "$sysver" ] && [ "$newest" = "$ours" ] && [ "$ours" != "$sysver" ]; then
        use_ours=1
      fi
    fi
    if [ "$use_ours" = 1 ]; then
      export LD_LIBRARY_PATH="${dir%/}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    fi
  done

  # Use the bundled libGLESv2 ONLY when the system has none AND has what it
  # needs to work: libGLdispatch, the glvnd core it links against, and an EGL
  # vendor driver for it to forward to. Without a vendor it would load and then
  # fail later with a worse message than the one the runner prints when it is
  # simply absent. See build-appimage.sh, "Staging a last-resort OpenGL ES".
  if ! printf '%s\n' "$LIBS" | grep -q 'libGLESv2\.so\.2' &&
     printf '%s\n' "$LIBS" | grep -q 'libGLdispatch\.so\.0' &&
     printf '%s\n' "$LIBS" | grep -qE 'libEGL_(mesa|nvidia)\.so\.0'; then
    export LD_LIBRARY_PATH="$HERE/usr/lib/fallback-gles${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi
fi

exec "$HERE/usr/bin/airclone" "$@"
APPRUN
chmod +x "$APPDIR/AppRun"
echo "  AppRun replaced with a launcher that chooses at run time"

say "Restoring the console program after patchelf"
mv "$CLI_STASH" "$APPDIR/usr/bin/airclone-cli"
chmod +x "$APPDIR/usr/bin/airclone-cli"
echo "  airclone-cli is untouched beside the app"

say "Checking the libraries a distro may not have are really inside"
# A POSITIVE check, because the ldd one below cannot do this job: ldd resolves
# against the BUILD MACHINE, which has every one of these installed, so it passes
# whether or not they were bundled. That is exactly how an AppImage ships looking
# verified and then fails on a user's machine.
for lib in libmpv.so.2 libsecret-1.so.0 libayatana-appindicator3.so.1; do
  if find "$APPDIR" -name "$lib" -print -quit | grep -q .; then
    echo "  $lib bundled"
  else
    echo "$lib is NOT in the AppDir — the AppImage would rely on the user having it." >&2
    exit 1
  fi
done

# libGLESv2 must be in the fallback directory and NOWHERE ELSE. A copy anywhere on
# the normal search path would be loaded ahead of the host's on every machine,
# which is precisely the breakage the fallback design exists to avoid.
if [ ! -s "$APPDIR/usr/lib/fallback-gles/libGLESv2.so.2" ]; then
  echo "libGLESv2.so.2 is missing from usr/lib/fallback-gles." >&2
  exit 1
fi
stray="$(find "$APPDIR" -name 'libGLESv2.so*' -not -path '*/fallback-gles/*' -print)"
if [ -n "$stray" ]; then
  echo "libGLESv2 landed outside the fallback, where it would shadow the host's:" >&2
  echo "$stray" >&2
  exit 1
fi
echo "  libGLESv2.so.2 staged as a fallback only, and nowhere else"

# The prefer-system libraries must be in their group directory and NOWHERE ELSE
# on the search path: a copy left in usr/lib would shadow the system's again.
if [ ! -s "$APPDIR/usr/lib/prefer-system/libwayland-client.so.0/libwayland-client.so.0" ]; then
  echo "libwayland-client.so.0 is missing from usr/lib/prefer-system." >&2
  exit 1
fi
for dir in "$APPDIR"/usr/lib/prefer-system/*/; do
  test -f "$dir/version" || { echo "no version file in $dir" >&2; exit 1; }
  for member in "$dir"*.so*; do
    name="$(basename "$member")"
    if [ -e "$APPDIR/usr/lib/$name" ]; then
      echo "$name is in usr/lib as well as prefer-system, where it would shadow the host's." >&2
      exit 1
    fi
  done
done
echo "  $(ls "$APPDIR/usr/lib/prefer-system" | wc -l) library groups prefer a newer system copy: $(ls "$APPDIR/usr/lib/prefer-system" | tr '\n' ' ')"

say "Checking the rclone engine is where the app will look for it"
# Deliberately NOT a find-anywhere check like the loop above. RcloneEngine
# resolves a bundled engine relative to its OWN binary
# (bundledDesktopBinary(): exeDir + "/rclone"), so a copy that linuxdeploy had
# relocated into usr/lib would satisfy `find` and be invisible to the app.
#
# Why fatal: without it the engine search falls through to `which rclone` and
# picks up whatever version happens to be on the user's PATH — or, on a machine
# with none, sits on first run downloading one. Both were reported on Ubuntu
# 24.04 against v0.8.3, which shipped no binary at all.
if [ -s "$APPDIR/usr/bin/rclone" ] && [ -x "$APPDIR/usr/bin/rclone" ]; then
  echo "  rclone is beside the executable ($(stat -c %s "$APPDIR/usr/bin/rclone") bytes)"
else
  echo "usr/bin/rclone is missing, empty or not executable — this AppImage would" >&2
  echo "download an engine on first run instead of using the bundled one." >&2
  exit 1
fi
# librclone.so is the in-process engine. A local build may leave it out, as the
# binary above is the fallback; release.yml refuses to.
if [ -s "$APPDIR/usr/bin/librclone.so" ]; then
  echo "  librclone.so is beside the executable (in-process engine available)"
else
  echo "  NOTE: no librclone.so — this AppImage ships the binary engine only."
fi

say "Checking the console program is beside the app"
if [ -s "$APPDIR/usr/bin/airclone-cli" ] && [ -x "$APPDIR/usr/bin/airclone-cli" ]; then
  help="$("$APPDIR/usr/bin/airclone-cli" --help)"
  case "$help" in
    *"Airclone command line."*) ;;
    *)
      echo "usr/bin/airclone-cli is in the AppDir but did not print its help." >&2
      exit 1
      ;;
  esac
  echo "  airclone-cli is beside the executable ($(stat -c %s "$APPDIR/usr/bin/airclone-cli") bytes) and prints help"
else
  echo "usr/bin/airclone-cli is missing, empty or not executable — this AppImage would have no console program." >&2
  exit 1
fi

say "Checking nothing is left unresolved"
# The failure this catches is the expensive one: an AppImage that builds, ships,
# and then refuses to start on a machine that happens to lack one library. Run it
# against the AppDir now rather than finding out from a bug report.
missing=0
while IFS= read -r -d '' elf; do
  # Read whole first. `| grep -q` under pipefail misses what it finds when ldd is
  # still writing (see the ios-ipa job in release.yml).
  needs="$(ldd "$elf" 2>/dev/null || true)"
  if [[ "$needs" == *'not found'* ]]; then
    echo "  UNRESOLVED in ${elf#"$APPDIR"/}:"
    grep 'not found' <<<"$needs" | sed 's/^/    /'
    missing=1
  fi
done < <(find "$APPDIR" -type f \( -name '*.so' -o -name '*.so.*' -o -name airclone -o -name airclone-cli \) -print0)
if [ "$missing" -ne 0 ]; then
  echo "Refusing to package an AppImage with unresolved libraries." >&2
  exit 1
fi
echo "  all libraries resolved"

say "Building the AppImage"
rm -f "$OUTPUT"
"$TOOLS/appimagetool" "$APPDIR" "$OUTPUT"

say "Done"
ls -lh "$OUTPUT"
echo "Run it with:  $OUTPUT"
