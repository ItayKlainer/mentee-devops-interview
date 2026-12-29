#!/usr/bin/env bash
# The first commit of each major.minor line is patch zero.
set -euo pipefail
line=$(cat VERSION)
if [[ ! $line =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "VERSION must contain major.minor, e.g. 1.0" >&2
  exit 1
fi
base=$(git log -1 --first-parent --format=%H -- VERSION)
[[ -n "$base" ]] || { echo "VERSION must be tracked" >&2; exit 1; }
patch=$(git rev-list --first-parent --count "$base..HEAD")
echo "$line.$patch"
