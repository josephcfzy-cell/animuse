#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-acting.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sources=()
while IFS= read -r -d '' path; do sources+=("$path"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name FoundationModelsPlanner.swift -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" -o "$work/test" "${sources[@]}" FilmActingTests/main.swift
"$work/test"
