#!/bin/bash
set -euo pipefail

# Package the existing local build; this does not build, notarize, or distribute it.
root=$(cd "$(dirname "$0")/.." && pwd -P)
app="$root/.build/Evie.app"
output="$root/.build/Evie.dmg"

if [[ ! -d "$app" ]]; then
  echo "Missing $app; run make build first." >&2
  exit 1
fi
codesign --verify --strict "$app"
if ! codesign -dv "$app" 2>&1 | grep '^Signature=adhoc$' >/dev/null; then
  echo "Expected an ad-hoc-signed app: $app" >&2
  exit 1
fi

stage=$(mktemp -d "$root/.build/evie-package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$stage/contents"
ditto "$app" "$stage/contents/Evie.app"
codesign --verify --strict "$stage/contents/Evie.app"
ln -s /Applications "$stage/contents/Applications"
hdiutil create -quiet -fs HFS+ -volname Evie -format UDZO \
  -srcfolder "$stage/contents" "$stage/Evie.dmg"
hdiutil verify -quiet "$stage/Evie.dmg"
mv -f "$stage/Evie.dmg" "$output"
printf 'DMG: %s\nSHA-256: ' "$output"
shasum -a 256 "$output"
