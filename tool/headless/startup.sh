#!/usr/bin/env bash
# Measure a profile build under Xvfb. Use LAB_BUILD_MODE=profile with build.sh.
source "$(dirname "$0")/common.sh"

build="${1:?usage: startup.sh BUILD [PAIRS]}"
pairs="${2:-10}"
usable_name "$build"
[[ "$pairs" =~ ^[1-9][0-9]*$ ]] || die "PAIRS must be a positive integer"
docker volume inspect "$PREFIX-build-$build" >/dev/null
layout="${LAB_STARTUP_LAYOUT:-explorer}"
size="${LAB_STARTUP_SIZE:-1280x800}"
[[ "$layout" =~ ^(explorer|mac|linux|airclone)$ ]] || die "invalid startup layout"
[[ "$size" =~ ^[0-9]+x[0-9]+$ ]] || die "invalid startup window size"
times="${LAB_STARTUP_TIMES:-250 500 900}"
[[ "$times" =~ ^[0-9]+( [0-9]+)*$ ]] || die "LAB_STARTUP_TIMES must be milliseconds, in order"
capture=()
if [ -n "${LAB_STARTUP_CAPTURE:-}" ]; then
  mkdir -p "$LAB_STARTUP_CAPTURE"
  captures="$(cd "$LAB_STARTUP_CAPTURE" && pwd)"
  capture=(-v "$(hostpath "$captures"):/out" -e LAB_STARTUP_CAPTURE=1)
fi


for ((pair = 1; pair <= pairs; pair++)); do
  docker run --rm --init --name "$PREFIX-startup-$build-$pair" "${limit[@]}" \
    --network none --cap-drop ALL --security-opt no-new-privileges \
    --shm-size 256m --memory "$(memory 6g)" "${capture[@]}" \
    -e LAB_STARTUP_LAYOUT="$layout" -e LAB_STARTUP_SIZE="$size" \
    -e LAB_STARTUP_TIMES="$times" \
    -v "$PREFIX-build-$build:/work:ro" \
    -v "$(hostpath "$LAB/scripts/startup-inside.sh"):/tmp/startup-inside.sh:ro" \
    -e HOME=/home/sample -e DISPLAY=:99 -e LIBGL_ALWAYS_SOFTWARE=1 \
    -e GALLIUM_DRIVER=llvmpipe -e GDK_BACKEND=x11 -e NO_AT_BRIDGE=1 \
    -e GSETTINGS_BACKEND=memory -e XDG_CONFIG_HOME=/home/sample/.config \
    -e XDG_DATA_HOME=/home/sample/.local/share -e XDG_CACHE_HOME=/home/sample/.cache \
    -e XDG_RUNTIME_DIR=/tmp/xdg-runtime \
    "$IMAGE" bash /tmp/startup-inside.sh "$pair"
done
