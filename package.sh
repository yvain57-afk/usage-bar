#!/bin/sh
set -eu
cd "$(dirname "$0")"
build="${1:-.build}"
app="$build/UsageBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sdk=$(xcrun --sdk macosx --show-sdk-path)
for arch in arm64 x86_64; do
  xcrun swiftc -parse-as-library -O -target "$arch-apple-macos14.0" -sdk "$sdk" \
    Sources/UsageBar/*.swift -o "$build/UsageBar-$arch"
done
xcrun lipo -create "$build/UsageBar-arm64" "$build/UsageBar-x86_64" -output "$app/Contents/MacOS/UsageBar"
cp Info.plist "$app/Contents/"
cp UsageBar.icns "$app/Contents/Resources/"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app"
