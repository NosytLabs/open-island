#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -emit-library -emit-module -module-name IslandCore \
    "$ROOT"/Sources/IslandCore/*.swift -o "$TEST_DIR/libIslandCore.dylib"
SOURCES=()
for source in "$ROOT"/Sources/OpenIsland/*.swift; do
    [[ "$source" == */AppMain.swift ]] || SOURCES+=("$source")
done
swiftc -I "$TEST_DIR" -L "$TEST_DIR" -lIslandCore \
    "${SOURCES[@]}" "$ROOT/Tests/ControllerTest.swift" -o "$TEST_DIR/controller-test"
ISLAND_STATE_DIR="$TEST_DIR/state" DYLD_LIBRARY_PATH="$TEST_DIR" "$TEST_DIR/controller-test"
