#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="CleanPro.app/Contents"
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
for arch in arm64 x86_64; do
  swiftc -target "$arch-apple-macosx$minimum" -O -module-name CleanPro -parse-as-library Sources/*.swift -o "$tmp/$arch"
done
mkdir -p "$app/MacOS" "$app/Resources"
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$app/MacOS/CleanPro"
cp Info.plist "$app/"
cp Resources/* LICENSE "$app/Resources/"
mkdir "$tmp/icon.iconset"
sips -s format png Resources/icon.svg --out "$tmp/icon.png" >/dev/null
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ $scale == 2 ]]; then suffix="@2x"; fi
    sips -Z "$((size*scale))" "$tmp/icon.png" --out "$tmp/icon.iconset/icon_${size}x${size}$suffix.png" >/dev/null
  done
done
iconutil -c icns "$tmp/icon.iconset" -o "$app/Resources/CleanPro.icns"
codesign --force --sign - CleanPro.app
codesign --verify --strict CleanPro.app
