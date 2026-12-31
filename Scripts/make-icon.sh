#!/bin/sh
# Regenerates Resources/AppIcon.icns from Scripts/make-icon.swift.
set -e
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
swift Scripts/make-icon.swift "$WORK/icon.png"
SET="$WORK/AppIcon.iconset"
mkdir "$SET"
for SIZE in 16 32 128 256 512; do
  sips -z $SIZE $SIZE "$WORK/icon.png" --out "$SET/icon_${SIZE}x${SIZE}.png" >/dev/null
  sips -z $((SIZE * 2)) $((SIZE * 2)) "$WORK/icon.png" --out "$SET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
