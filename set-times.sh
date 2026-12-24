#!/usr/bin/env bash
# Gives the demo files their dates of summer 2026 again (git does not keep them).
# mac, linux, Git Bash: bash set-times.sh [KIT_FOLDER]. The dates are local time.
set -euo pipefail
cd "${1:-$(dirname "$0")}"
# times.tsv has the deepest first, so a folder comes after what is in it.
while IFS=$'\t' read -r when path; do
  touch -t "$when" "$path"
done < times.tsv
echo "set the dates of $(wc -l < times.tsv | tr -d ' ') files and folders"
