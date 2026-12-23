#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-distance.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${DISTANCE_OUTPUT:-"$work/results"}
sw=${SWIFTC:-swiftc}
"$sw" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/MultiplaneControls.swift Animuse/Render/Renderer.swift UITests/MultiplaneUITests.swift
{ echo 'import Foundation'; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$work/Errors.swift"
src=()
while IFS= read -r -d '' file; do src+=("$file"); done < <(find Animuse/Core Animuse/AI Animuse/Character Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift -print0)
"$sw" -swift-version 5 -module-cache-path "$work/modules" -whole-module-optimization -num-threads "${SWIFT_JOBS:-2}" \
    ${src[@]+"${src[@]}"} Animuse/Render/RenderInputs.swift Animuse/Export/StandaloneSVG.swift "$work/Errors.swift" \
    TrueDistanceTests/main.swift -o "$work/check"
"$work/check" "$out"
if [[ ${DISTANCE_PIXELS:-0} == 1 ]]; then
    python3 -B TrueDistanceTests/pixels.py "$out"
fi
