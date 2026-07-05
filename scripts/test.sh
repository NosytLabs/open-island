#!/bin/bash
# OpenIsland test runner. Compiles IslandCore + tests together as one
# compilation unit so tests run against the *real* source — no copy-paste.
#
# Usage: ./scripts/test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

{
    cat "$ROOT"/Sources/IslandCore/IslandCore.swift
    echo
    cat "$ROOT"/Sources/IslandCore/Identity.swift
    echo
    cat "$ROOT"/Sources/OpenIsland/Elapsed.swift
    echo
    cat "$ROOT"/Tests/TestRunner.swift
} | swift -