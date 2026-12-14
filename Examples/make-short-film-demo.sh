#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-short.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sources=()
while IFS= read -r -d '' file; do sources+=("$file"); done < <(
    find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -type f -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -O -j "${SWIFT_JOBS:-4}" -o "$work/demo" "${sources[@]}" Examples/main.swift
"$work/demo" "${1:-Examples/Generated}"
