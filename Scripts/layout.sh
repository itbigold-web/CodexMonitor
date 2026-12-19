#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 -module-cache-path .build/modules Sources/Data.swift Sources/Monitor.swift Sources/Views.swift Tests/LayoutCheck.swift -o .build/layoutcheck
.build/layoutcheck
