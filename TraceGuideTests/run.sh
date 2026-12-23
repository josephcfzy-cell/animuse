#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-trace.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sources=()
# Explicit paths: the system bash 3.2 does not expand braces inside a process substitution.
while IFS= read -r -d '' p; do sources+=("$p"); done < <(# The AI sources reach three Export types (master recovery, batch queue and checkpoints).
find Animuse/Core Animuse/Character Animuse/AI \
    Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift -print0)
"${SWIFTC:-swiftc}" -swift-version 5 -j "${SWIFT_JOBS:-3}" -module-cache-path "$work/modules" -o "$work/test" ${sources[@]+"${sources[@]}"} TraceGuideTests/main.swift
"$work/test"
