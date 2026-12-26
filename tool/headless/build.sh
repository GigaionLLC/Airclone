#!/usr/bin/env bash
# Builds the Linux release app from a checkout, in a container.
#
#   build.sh CHECKOUT [NAME] [--from OTHER]
#
# NAME (default "main") keeps builds apart; run.sh --build NAME runs it. A new NAME
# with --from starts as a copy of another build, which saves the native compile.
source "$(dirname "$0")/common.sh"
mode="${LAB_BUILD_MODE:-release}"
[[ "$mode" = release || "$mode" = profile ]] || die "LAB_BUILD_MODE must be release or profile"

checkout="" name="" from=""
while [ $# -gt 0 ]; do
  case "$1" in
    --from) from="${2:?--from needs a build name}"; shift 2 ;;
    -*) die "unknown option: $1" ;;
    *) if [ -z "$checkout" ]; then checkout="$1"; elif [ -z "$name" ]; then name="$1"; else die "too many arguments"; fi; shift ;;
  esac
done
[ -n "$checkout" ] || die "usage: build.sh CHECKOUT [NAME] [--from OTHER]"
name="${name:-main}"; usable_name "$name"
checkout="$(cd "$checkout" && pwd)"
[ -f "$checkout/app/pubspec.yaml" ] || die "not an Airclone checkout: $checkout"

# The pin lives in release.yml and nowhere else.
pin="$(sed -n 's/^ *RCLONE_VERSION: *\(v[0-9.]*\).*/\1/p' "$checkout/.github/workflows/release.yml" | head -1)"
[ -n "$pin" ] || die "no rclone version in release.yml"
before="$(docker image inspect -f '{{.Id}}' "$IMAGE" 2>/dev/null || true)"
docker build -q -t "$IMAGE" --build-arg "rclone_pin=$pin" "$(hostpath "$LAB")" >/dev/null
if [ -n "$before" ] && [ "$before" != "$(docker image inspect -f '{{.Id}}' "$IMAGE")" ]; then
  docker rmi "$before" >/dev/null 2>&1 || true # the one this replaced; it stays when it is in use
fi

seed=()
if [ -n "$from" ]; then
  usable_name "$from"
  docker volume inspect "$PREFIX-build-$from" >/dev/null 2>&1 || die "no build called $from"
  seed=(-v "$PREFIX-build-$from:/from:ro")
fi

# Only app/ and packages/, read only: the rest of a checkout can hold secrets.
docker run --rm --init --name "$PREFIX-building-$name" "${limit[@]}" \
  --memory "$(memory 12g)" \
  --cap-drop ALL --security-opt no-new-privileges \
  -e LAB_BUILD_MODE="$mode" -e PUB_CACHE=/cache/pub -e CARGO_HOME=/cache/cargo \
  -v "$(hostpath "$checkout/app"):/src/app:ro" \
  -v "$(hostpath "$checkout/packages"):/src/packages:ro" \
  -v "$PREFIX-cache:/cache" -v "$PREFIX-build-$name:/work" "${seed[@]}" \
  "$IMAGE" bash /opt/lab/build_app.sh
echo "built: $name"
