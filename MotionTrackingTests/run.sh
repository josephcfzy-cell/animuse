#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-motion.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
python3 MotionTrackingTests/fixtures.py "$scratch"
src=()
while IFS= read -r -d '' path; do src+=("$path"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift -type f -print0
)
if [[ "$(uname -s)" == Linux ]]; then
  src+=(-I MotionTrackingTests/HostPNG MotionTrackingTests/HostPNG.swift)
fi
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" \
  -j "${SWIFT_JOBS:-3}" -o "$scratch/check" ${src[@]+"${src[@]}"} MotionTrackingTests/Recovery.swift MotionTrackingTests/main.swift
"$scratch/check" "$scratch"
