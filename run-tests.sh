#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/.build/core-tests"
mkdir -p "$BUILD"
xcrun swiftc "$ROOT/GateWorktimeIOS/WorktimeCore.swift" "$ROOT/Tests/main.swift" -o "$BUILD/core-tests"
TZ=Asia/Shanghai "$BUILD/core-tests"
