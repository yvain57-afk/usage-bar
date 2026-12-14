#!/bin/sh
set -eu
cd "$(dirname "$0")"
build="${1:-.build}"
swift build --scratch-path "$build" -c release
bin=$(swift build --scratch-path "$build" -c release --show-bin-path)
app="$build/UsageBar.app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/UsageBar" "$app/Contents/MacOS/UsageBar"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
