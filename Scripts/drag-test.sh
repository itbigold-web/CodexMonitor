#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 -module-cache-path .build/modules -target "$(uname -m)-apple-macos13.0" -D PREVIEW Sources/*.swift Tests/DragCheck.swift -o .build/dragcheck
.build/dragcheck
