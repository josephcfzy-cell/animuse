#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-trace.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sources=()
while IFS= read -r -d '' p; do sources+=("$p"); done < <(find Animuse/{Core,Character,AI} -name '*.swift' ! -name FoundationModelsPlanner.swift -print0)
"${SWIFTC:-swiftc}" -swift-version 5 -j "${SWIFT_JOBS:-3}" -module-cache-path "$work/modules" -o "$work/test" "${sources[@]}" TraceGuideTests/main.swift
"$work/test"
