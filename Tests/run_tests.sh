#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_BIN="$(mktemp -d)/serial_engine_tests"
trap 'rm -rf "$(dirname "$TMP_BIN")"' EXIT

(
    cd "$ROOT_DIR"
    swiftc \
        -import-objc-header "Sources/SerialBridge.h" \
        -framework IOKit \
        "Sources/SerialEngine.swift" \
        "Tests/SerialEngineTests.swift" \
        -o "$TMP_BIN"
)

"$TMP_BIN"
