#!/bin/sh
# Builds the release files that install.sh and install.ps1 download.
#
#   scripts/package-release.sh [output directory]     (default: dist)
#
# Output: aws-modernize.tar.gz, aws-modernize.zip, install.sh, install.ps1, checksums.txt
# Publish them as the assets of a GitHub release tagged v<VERSION>, for example:
#   gh release create "v$(cat VERSION)" dist/*
set -eu

SKILL="aws-modernize"
ROOT=$(cd "$(dirname "$0")/.." && pwd -P)
OUT=${1:-"$ROOT/dist"}

command -v zip >/dev/null 2>&1 || { echo "error: zip is required" >&2; exit 1; }
if command -v sha256sum >/dev/null 2>&1; then
  sha256_of() { sha256sum "$1" | awk '{print $1}'; }
else
  sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }
fi

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd -P)
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/$SKILL/skills" "$STAGE/$SKILL/harness"
cp "$ROOT/VERSION" "$STAGE/$SKILL/"
cp -R "$ROOT/skills/$SKILL" "$STAGE/$SKILL/skills/"
cp "$ROOT/harness/rules.md" "$ROOT/harness/mcp-servers.txt" "$STAGE/$SKILL/harness/"
find "$STAGE" -name .DS_Store -exec rm -f {} +

for f in "$SKILL.tar.gz" "$SKILL.zip" install.sh install.ps1 checksums.txt; do rm -f "$OUT/$f"; done
# COPYFILE_DISABLE keeps macOS tar from adding ._* metadata files.
(cd "$STAGE" && COPYFILE_DISABLE=1 tar -czf "$OUT/$SKILL.tar.gz" "$SKILL")
(cd "$STAGE" && zip -qr "$OUT/$SKILL.zip" "$SKILL")
cp "$ROOT/install.sh" "$ROOT/install.ps1" "$OUT/"

(
  cd "$OUT"
  for f in "$SKILL.tar.gz" "$SKILL.zip" install.sh install.ps1; do
    printf '%s  %s\n' "$(sha256_of "$f")" "$f"
  done >checksums.txt
)

echo "Release files for $SKILL $(cat "$ROOT/VERSION") written to $OUT:"
ls -1 "$OUT"
