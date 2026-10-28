#!/bin/bash
# OpenIsland test runner. Compiles IslandCore + tests together as one
# compilation unit so tests run against the *real* source — no copy-paste.
#
# Usage: ./scripts/test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if ! command -v swift >/dev/null 2>&1; then
    echo "swift is required for IslandCore tests (install Xcode Command Line Tools)" >&2
    exit 1
fi

{
    cat "$ROOT"/Sources/IslandCore/IslandCore.swift
    echo
    cat "$ROOT"/Sources/IslandCore/Identity.swift
    echo
    cat "$ROOT"/Sources/OpenIsland/Elapsed.swift
    echo
    cat "$ROOT"/Tests/TestRunner.swift
} | swift -

if ! command -v node >/dev/null 2>&1; then
    echo "node is required for OpenIsland plugin tests (Node 18+)" >&2
    exit 1
fi

echo
echo "OpenIsland plugin tests"
echo "======================="
node "$ROOT/Tests/plugin.test.js"
node --test "$ROOT/Tests/plugin-v1-safety.test.js"
node --test "$ROOT/Tests/plugin-v2.test.js"

if [[ "$(uname)" == Darwin ]]; then
    bash "$ROOT/scripts/test-controller.sh"
fi
