# Shared by build.sh, run.sh and act.sh.
set -euo pipefail
export MSYS_NO_PATHCONV=1 # Git Bash must leave /work and the like alone

LAB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${LAB_IMAGE:-airclone-headless}" # another tag keeps a changed lab away from a running one
PREFIX=airclone-headless
limit=(); [ -z "${LAB_CPUS:-}" ] || limit=(--cpus "$LAB_CPUS") # leaves the rest of the PC alone
# LAB_MEMORY overrides the memory cap (12g for a build, 6g for a run).
memory() { printf '%s\n' "${LAB_MEMORY:-$1}"; }

die() { echo "$*" >&2; exit 2; }
# Docker Desktop wants D:/x where Git Bash says /d/x.
hostpath() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
usable_name() { [[ "$1" =~ ^[a-z0-9][a-z0-9_-]{0,40}$ ]] || die "a name is a-z, 0-9, - and _, not: $1"; }
docker info >/dev/null 2>&1 || die "Docker is not running"
