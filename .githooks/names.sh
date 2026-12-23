#!/bin/sh
# Reads text, and refuses it when it has a name from the private list:
#   $AIRCLONE_PRIVATE_NAMES, else reference/private-names.txt in the main clone.
# One extended regular expression in a line, any case; # starts a comment. That
# file is never committed: a list of the real names would publish them. Without
# it there is nothing to compare with, and everything passes.
list="${AIRCLONE_PRIVATE_NAMES:-$(cd "$(git rev-parse --git-common-dir)/.." && pwd)/reference/private-names.txt}"
[ -f "$list" ] || exit 0
names=$(tr -d '\r' <"$list" | grep -vE '^[[:space:]]*(#|$)')
[ -n "$names" ] || exit 0
found=$(LC_ALL=C grep -aniE -e "$names") || exit 0
echo "A real name from $list is in $1:" >&2
echo "$found" | cut -c1-200 >&2
echo "Use an invented one (AGENT.md rule 21)." >&2
exit 1
