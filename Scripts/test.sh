#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -O -swift-version 5 -module-cache-path .build/modules Sources/Position.swift Sources/Data.swift Sources/Monitor.swift Tests/Check.swift -o .build/check
.build/check "$@"
