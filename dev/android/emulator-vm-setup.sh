#!/usr/bin/env bash
# Prepare a Linux VM to run Airclone's Android emulators with KVM and no GPU.
#
#   dev/android/emulator-vm-setup.sh
#
# Installs the Ubuntu packages the emulator, adb and Xvfb need (JDK 17 among
# them), then under $ANDROID_HOME: the Android command-line tools,
# platform-tools, the emulator, the system images and four AVDs:
#   airclone_phone  phone,   API 36, 4096 MB, 4 cores
#   airclone_tab    tablet,  API 36, 4096 MB, 4 cores
#   airclone_tv     TV,      API 36, 2048 MB, 4 cores (tv_1080p)
#   airclone_api26  phone,   API 26, 2048 MB, 4 cores (oldest supported; minSdk 26)
# Re-runnable: what is already there at the pinned version is kept. Downloads
# come from dl.google.com and Ubuntu's archive only, and every archive is
# checked against the checksum published in Google's repository XML before it
# is unpacked (the sdkmanager checks the system-image zips itself). Only the
# android-sdk-license licence is accepted.
set -euo pipefail

# --- pinned versions (Google repository2-3.xml / sys-img2-3.xml, 2026-12-25)
ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"
ANDROID_HOME="${ANDROID_HOME%/}"
CMDLINE_TOOLS_VERSION="24.0"
CMDLINE_TOOLS_BUILD="17093898"
CMDLINE_TOOLS_SHA1="004febf4fc1c08a429c3a8bb9811ce5b48c69652"
PLATFORM_TOOLS_VERSION="37.0.4"
PLATFORM_TOOLS_SHA1="ea47cb02c83c6194957d618fe62c3d68bccd7f38"
EMULATOR_VERSION="37.3.10"
EMULATOR_BUILD="${EMULATOR_BUILD:-16970787}"
EMULATOR_SHA1="${EMULATOR_SHA1:-5f7314368fc6c05c937f6991bb4106214dc389e7}"

PHONE_IMAGE="system-images;android-36;google_apis;x86_64"
PHONE_IMAGE_REV="7"
PHONE_IMAGE_SHA1="c6bf44bdcd885bb902b4ba752d111a073ad7a817"
TV_IMAGE="system-images;android-36;android-tv;x86_64"
TV_IMAGE_REV="4"
TV_IMAGE_SHA1="76ce3bce72a6834949ec880de38c3890f9b5fa11"
API26_IMAGE="system-images;android-26;google_apis;x86_64"
API26_IMAGE_REV="16"
API26_IMAGE_SHA1="0eb13cc91cf164b617eaf85e4030289cb18189de"

AVD_PHONE="airclone_phone"
AVD_PHONE_DEVICE="pixel_6"
AVD_PHONE_RAM_MB="4096"
AVD_PHONE_CORES="4"
AVD_TABLET="airclone_tab"
AVD_TABLET_RAM_MB="4096"
AVD_TABLET_CORES="4"
AVD_TV="airclone_tv"
AVD_TV_DEVICE="tv_1080p"
AVD_TV_RAM_MB="2048"
AVD_TV_CORES="4"
AVD_API26="airclone_api26"
AVD_API26_RAM_MB="2048"
AVD_API26_CORES="4"

DL="https://dl.google.com/android/repository"
CMDLINE_TOOLS_ZIP="commandlinetools-linux-${CMDLINE_TOOLS_BUILD}_latest.zip"
PLATFORM_TOOLS_ZIP="platform-tools_r${PLATFORM_TOOLS_VERSION}-linux.zip"
EMULATOR_ZIP="emulator-linux_x64-${EMULATOR_BUILD}.zip"
CACHE_DIR="${ANDROID_HOME}/.downloads"

SYSTEM_PACKAGES=(
  openjdk-17-jdk-headless
  xvfb xauth unzip wget curl ca-certificates
  libpulse0 libx11-6 libxcomposite1 libxcursor1 libxi6 libxtst6 libnss3 libxrandr2
  libgl1 libgl1-mesa-dri libegl1 libgles2 libglu1-mesa mesa-utils
  libasound2t64 libxdamage1 libxfixes3 libxrender1 libxt6 libsm6 libice6
  libfontconfig1 libfreetype6 python3-pil
)

log() { printf '[setup] %s\n' "$*"; }
die() { printf '[setup] error: %s\n' "$*" >&2; exit 1; }

# Every rm -rf goes through this: never an empty path, and only inside
# ANDROID_HOME (which is also where this script's own temp folders live).
safe_rm_rf() {
  local path="${1:-}"
  [ -n "$path" ] || die "refusing rm -rf of an empty path"
  case "$path" in
    "$ANDROID_HOME"/*) ;;
    "$ANDROID_HOME") die "refusing rm -rf of ANDROID_HOME" ;;
    *) die "refusing rm -rf outside ANDROID_HOME: $path" ;;
  esac
  if [ "$path" = "/" ] || [ "$path" = "$ANDROID_HOME" ]; then
    die "refusing rm -rf of $path"
  fi
  rm -rf -- "$path"
}

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo"

# --- system packages --------------------------------------------------------
missing=()
for pkg in "${SYSTEM_PACKAGES[@]}"; do
  dpkg -s "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
done
if [ "${#missing[@]}" -gt 0 ]; then
  log "installing system packages: ${missing[*]}"
  $SUDO apt-get update -qq
  $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
else
  log "system packages already installed"
fi

if [ -d /usr/lib/jvm/java-17-openjdk-amd64 ]; then
  export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
  export PATH="$JAVA_HOME/bin:$PATH"
fi
java -version 2>&1 | head -1 | grep -q 'version "17\.' || die "JDK 17 is not the java on PATH"
log "$(java -version 2>&1 | head -1)"

# --- download + checksum ----------------------------------------------------
fetch_verified() { # url sha1 dest
  local url="$1" sha1="$2" dest="$3"
  if [ -f "$dest" ] && printf '%s  %s\n' "$sha1" "$dest" | sha1sum -c --status -; then
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  log "downloading $url"
  curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$dest.part" "$url"
  if ! printf '%s  %s\n' "$sha1" "$dest.part" | sha1sum -c --status -; then
    rm -f "$dest.part"
    die "checksum mismatch for $url"
  fi
  mv "$dest.part" "$dest"
}

# Replace a directory from a zip only when its Pkg.Revision differs. The
# Google zips hold one top-level directory (platform-tools/, emulator/).
install_zip() { # zip dest wanted_revision
  local zip="$1" dest="$2" want="$3"
  if [ -x "$dest/emulator" ] || [ -x "$dest/adb" ]; then
    if grep -qs "^Pkg.Revision=${want}$" "$dest/source.properties"; then
      log "$(basename "$dest") already at revision $want"
      return 0
    fi
  fi
  log "unpacking $(basename "$zip") -> $dest"
  local tmp top
  tmp="$(mktemp -d "${ANDROID_HOME}/.unpack.XXXXXX")"
  unzip -q -o "$zip" -d "$tmp"
  top="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)"
  [ -n "$top" ] || die "no directory in $zip"
  safe_rm_rf "$dest"
  mv "$top" "$dest"
  safe_rm_rf "$tmp"
}

mkdir -p "$ANDROID_HOME" "$CACHE_DIR"

# --- command-line tools -----------------------------------------------------
fetch_verified "$DL/$CMDLINE_TOOLS_ZIP" "$CMDLINE_TOOLS_SHA1" "$CACHE_DIR/$CMDLINE_TOOLS_ZIP"
if ! grep -qs "^Pkg.Revision=${CMDLINE_TOOLS_VERSION}$" "$ANDROID_HOME/cmdline-tools/latest/source.properties"; then
  log "unpacking command-line tools $CMDLINE_TOOLS_VERSION"
  tmp="$(mktemp -d "$ANDROID_HOME/.unpack.XXXXXX")"
  unzip -q -o "$CACHE_DIR/$CMDLINE_TOOLS_ZIP" -d "$tmp"
  safe_rm_rf "$ANDROID_HOME/cmdline-tools/latest"
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  mv "$tmp/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  safe_rm_rf "$tmp"
else
  log "command-line tools already at $CMDLINE_TOOLS_VERSION"
fi
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
AVDMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager"
[ -x "$SDKMANAGER" ] || die "sdkmanager missing at $SDKMANAGER"
export ANDROID_SDK_ROOT="$ANDROID_HOME"

# --- licences: accept android-sdk-license only ------------------------------
# cmdline-tools 24.0 says --licenses is no longer needed and hands off to
# Android CLI, which writes android-sdk-license when it installs an image.
# Older sdkmanager asks interactively, so drive that through a pty and answer
# yes only to android-sdk-license; after the installs, fail if any licence file
# other than android-sdk-license was accepted.
python3 - "$SDKMANAGER" "$ANDROID_HOME" <<'PY'
import os, pty, re, select, subprocess, sys

sdkmanager, sdk_root = sys.argv[1], sys.argv[2]
master, slave = pty.openpty()
proc = subprocess.Popen(
    [sdkmanager, "--sdk_root=" + sdk_root, "--licenses"],
    stdin=slave, stdout=slave, stderr=slave, close_fds=True,
)
os.close(slave)
buf = b""
accepted, declined = [], []
prompt = re.compile(rb"Accept\? \(y/N\)")
while True:
    ready, _, _ = select.select([master], [], [], 1.0)
    if master in ready:
        try:
            data = os.read(master, 4096)
        except OSError:
            data = b""
        if not data:
            break
        sys.stdout.buffer.write(data)
        sys.stdout.buffer.flush()
        buf += data
        while True:
            m = prompt.search(buf)
            if not m:
                break
            before = buf[:m.start()].decode("utf-8", "replace")
            names = re.findall(r"License\s+([^\s:]+):", before)
            name = names[-1] if names else "unknown"
            if name == "android-sdk-license":
                os.write(master, b"y\n")
                accepted.append(name)
            else:
                os.write(master, b"n\n")
                declined.append(name)
            buf = buf[m.end():]
    elif proc.poll() is not None:
        break
rc = proc.wait()
os.close(master)
print("[setup] licences accepted:", ", ".join(sorted(set(accepted))) or "none new")
if declined:
    print("[setup] error: declined non-android-sdk-license: " + ", ".join(sorted(set(declined))), file=sys.stderr)
    sys.exit(1)
sys.exit(rc)
PY

# --- platform-tools, emulator, system images --------------------------------
fetch_verified "$DL/$PLATFORM_TOOLS_ZIP" "$PLATFORM_TOOLS_SHA1" "$CACHE_DIR/$PLATFORM_TOOLS_ZIP"
install_zip "$CACHE_DIR/$PLATFORM_TOOLS_ZIP" "$ANDROID_HOME/platform-tools" "$PLATFORM_TOOLS_VERSION"

fetch_verified "$DL/$EMULATOR_ZIP" "$EMULATOR_SHA1" "$CACHE_DIR/$EMULATOR_ZIP"
install_zip "$CACHE_DIR/$EMULATOR_ZIP" "$ANDROID_HOME/emulator" "$EMULATOR_VERSION"

image_dir() { # package
  local rel="${1#system-images;}"
  rel="${rel//;/\/}"
  printf '%s/system-images/%s' "$ANDROID_HOME" "$rel"
}

ensure_image() { # package revision published_sha1
  local pkg="$1" rev="$2" sha1="$3" dir
  dir="$(image_dir "$pkg")"
  if [ -f "$dir/package.xml" ]; then
    log "system image already installed: $pkg (rev $rev, published sha1 $sha1)"
  else
    log "installing $pkg (rev $rev, published sha1 $sha1)"
    "$SDKMANAGER" --sdk_root="$ANDROID_HOME" "$pkg" < /dev/null
  fi
  [ -f "$dir/package.xml" ] || die "system image missing at $dir"
  grep -qs "^Pkg.Revision=${rev}$" "$dir/source.properties" || die "system image $pkg is not revision $rev"
}

ensure_image "$PHONE_IMAGE" "$PHONE_IMAGE_REV" "$PHONE_IMAGE_SHA1"
ensure_image "$TV_IMAGE" "$TV_IMAGE_REV" "$TV_IMAGE_SHA1"
ensure_image "$API26_IMAGE" "$API26_IMAGE_REV" "$API26_IMAGE_SHA1"

# sdkmanager can unpack the emulator it ships while installing an image; put
# the pinned emulator back if that changed the version.
if ! grep -qs "^Pkg.Revision=${EMULATOR_VERSION}$" "$ANDROID_HOME/emulator/source.properties"; then
  log "restoring pinned emulator $EMULATOR_VERSION"
  install_zip "$CACHE_DIR/$EMULATOR_ZIP" "$ANDROID_HOME/emulator" "$EMULATOR_VERSION"
fi

# Only the standard SDK licence may be accepted. Check what the installed
# images declare first; then drop any extra licence file the SDK tool left
# behind (Android CLI writes android-sdk-preview-license when unpacking the TV
# image even though that image's package.xml declares only android-sdk-license).
LIC_DIR="$ANDROID_HOME/licenses"
for pkg in "$PHONE_IMAGE" "$TV_IMAGE" "$API26_IMAGE"; do
  dir="$(image_dir "$pkg")"
  bad_lic="$(grep -o 'uses-license ref="[^"]*"' "$dir/package.xml" 2>/dev/null |
    grep -v 'android-sdk-license' || true)"
  [ -z "$bad_lic" ] || die "system image $pkg needs another licence: $bad_lic"
done
[ -f "$LIC_DIR/android-sdk-license" ] || die "android-sdk-license was not accepted"
other_licences="$(find "$LIC_DIR" -maxdepth 1 -type f ! -name android-sdk-license -printf '%f ' 2>/dev/null || true)"
if [ -n "$other_licences" ]; then
  log "removing undeclared SDK licence file(s): $other_licences"
  find "$LIC_DIR" -maxdepth 1 -type f ! -name android-sdk-license -delete
fi

# --- AVDs -------------------------------------------------------------------
AVD_HOME="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
device_ids="$("$AVDMANAGER" list device -c 2>/dev/null | tr -d '\r' || true)"
# Also accept the names from the full listing ("id: 1 or \"pixel_6\""), so the
# lookup works whichever form the compact listing uses.
device_ids_full="$("$AVDMANAGER" list device 2>/dev/null | tr -d '\r' |
  sed -n 's/^id: [0-9][0-9]* or "\([^"]*\)".*$/\1/p' || true)"
device_ids="${device_ids}
${device_ids_full}"
pick_device() { # candidate...
  local c
  for c in "$@"; do
    if printf '%s\n' "$device_ids" | grep -Fxq "$c"; then
      printf '%s\n' "$c"
      return 0
    fi
  done
  return 1
}

set_ini() { # cfg key value
  local cfg="$1" key="$2" value="$3"
  if grep -q "^${key}=" "$cfg"; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$cfg"
  else
    printf '%s=%s\n' "$key" "$value" >> "$cfg"
  fi
}

ensure_avd() { # name image device ram_mb cores
  local name="$1" image="$2" device="$3" ram="$4" cores="$5"
  local cfg="$AVD_HOME/${name}.avd/config.ini"
  if [ ! -f "$cfg" ]; then
    log "creating AVD $name ($image, device $device)"
    printf 'no\n' | "$AVDMANAGER" create avd --force -n "$name" -k "$image" -d "$device"
  else
    log "AVD $name already exists"
  fi
  [ -f "$cfg" ] || die "AVD config missing at $cfg"
  set_ini "$cfg" hw.ramSize "$ram"
  set_ini "$cfg" hw.cpu.ncore "$cores"
  set_ini "$cfg" hw.keyboard yes
  set_ini "$cfg" hw.gpu.enabled yes
  set_ini "$cfg" hw.gpu.mode auto
  set_ini "$cfg" disk.dataPartition.size 6G
}

phone_device="$(pick_device "$AVD_PHONE_DEVICE")" || die "device profile $AVD_PHONE_DEVICE not found"
tablet_device="$(pick_device pixel_tablet medium_tablet "10.1in WXGA (Tablet)" pixel_c "Nexus 10")" ||
  die "no tablet device profile found"
tv_device="$(pick_device "$AVD_TV_DEVICE")" || die "device profile $AVD_TV_DEVICE not found"
api26_device="$(pick_device pixel_2 pixel "Nexus 5X" "Nexus 5")" ||
  die "no API 26 phone device profile found"

ensure_avd "$AVD_PHONE" "$PHONE_IMAGE" "$phone_device" "$AVD_PHONE_RAM_MB" "$AVD_PHONE_CORES"
ensure_avd "$AVD_TABLET" "$PHONE_IMAGE" "$tablet_device" "$AVD_TABLET_RAM_MB" "$AVD_TABLET_CORES"
ensure_avd "$AVD_TV" "$TV_IMAGE" "$tv_device" "$AVD_TV_RAM_MB" "$AVD_TV_CORES"
ensure_avd "$AVD_API26" "$API26_IMAGE" "$api26_device" "$AVD_API26_RAM_MB" "$AVD_API26_CORES"

# --- acceleration check -----------------------------------------------------
if [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
  die "/dev/kvm is not readable and writable by $(id -un)"
fi
accel="$("$ANDROID_HOME/emulator/emulator" -accel-check 2>&1)" || {
  printf '%s\n' "$accel" >&2
  die "emulator -accel-check failed"
}
printf '%s\n' "$accel"
printf '%s\n' "$accel" | grep -q "is installed and usable" || die "KVM is not usable without sudo"

log "emulator: $("$ANDROID_HOME/emulator/emulator" -version 2>&1 | head -1)"
log "adb: $("$ANDROID_HOME/platform-tools/adb" version 2>&1 | head -1)"
log "AVDs: $AVD_PHONE ($AVD_HOME/$AVD_PHONE.avd/config.ini), $AVD_TABLET, $AVD_TV, $AVD_API26"
log "done"
