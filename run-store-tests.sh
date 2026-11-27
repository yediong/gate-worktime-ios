#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/.build/store-tests"
mkdir -p "$BUILD"
# Compile the actual GateStore declaration verbatim, without the iOS App scene.
python3 - "$ROOT/GateWorktimeIOS/GateWorktimeApp.swift" "$BUILD/GateStore.swift" <<'PY'
from pathlib import Path
import sys
s = Path(sys.argv[1]).read_text()
body = s[s.index('struct GateStoreError:'):s.index('extension Color {')]
Path(sys.argv[2]).write_text('import Foundation\nimport Combine\n\n' + body)
PY
xcrun swiftc -parse-as-library "$ROOT/GateWorktimeIOS/WorktimeCore.swift" "$BUILD/GateStore.swift" "$ROOT/Tests/StoreTests.swift" -o "$BUILD/store-tests"
TZ=Asia/Shanghai "$BUILD/store-tests" "$BUILD/fixtures"
