#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out=".build/Codex Monitor.app"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources" .build/Monitor.iconset
cp Info.plist "$out/Contents/"
plutil -lint "$out/Contents/Info.plist"
swiftc -swift-version 5 -module-cache-path .build/modules Scripts/Icon.swift -o .build/icon
.build/icon
swiftc -O -whole-module-optimization -swift-version 5 -module-cache-path .build/modules -target "$(uname -m)-apple-macos13.0" Sources/*.swift -o "$out/Contents/MacOS/CodexMonitor"
codesign --force --sign - "$out"
codesign --verify --strict --verbose "$out"
echo "$out"
