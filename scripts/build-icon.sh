#!/usr/bin/env bash
# Refresh the checked-in ICNS after editing the SVG. App builds only copy the ICNS.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/redmi-buds-icon.XXXXXX")"
trap 'rm -rf "$work"' EXIT
iconset="$work/AppIcon.iconset"
mkdir "$iconset"

for size in 16 32 64 128 256 512 1024; do
    rsvg-convert -w "$size" -h "$size" "$root/assets/AppIcon.svg" -o "$work/$size.png"
done
for size in 16 32 128 256 512; do
    cp "$work/$size.png" "$iconset/icon_${size}x${size}.png"
    cp "$work/$((2 * size)).png" "$iconset/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$iconset" -o "$root/assets/AppIcon.icns"
