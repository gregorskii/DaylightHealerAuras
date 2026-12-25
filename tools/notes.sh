#!/bin/sh
# Print CHANGELOG.md's section for one version (the release notes).
set -e
cd "$(dirname "$0")/.."
VERSION="${1:?usage: tools/notes.sh <version>}"
awk -v v="$VERSION" '
  /^## / { if (on) exit; if (index($0, "[" v "]") || index($0, " " v)) { on = 1; next } }
  on { print }
' CHANGELOG.md
