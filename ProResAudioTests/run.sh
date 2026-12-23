#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-prores-audio.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
out=${PRORES_OUTPUT:-"$tmp/output"}
sw=${SWIFTC:-swiftc}
"$sw" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/Export/{Exporter,ProResAudioMovie}.swift Animuse/UI/{ExportPanel,StudioHandoffSheet}.swift \
    Animuse/App/{AppModel+IO,AppModel+StudioHandoff}.swift NativeTests/ProResAudioAcceptanceTests.swift
src=()
while IFS= read -r -d '' path; do src+=("$path"); done < <(find Animuse/Core Animuse/Character Animuse/AI Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift -print0)
"$sw" -swift-version 5 -module-cache-path "$tmp/modules" -whole-module-optimization -num-threads "${SWIFT_JOBS:-2}" \
    ${src[@]+"${src[@]}"} Animuse/Audio/{AudioMixEngine,VoiceSamples}.swift Animuse/Export/ProResSoundtrack.swift \
    ProResAudioTests/main.swift -o "$tmp/check"
"$tmp/check" "$out"
if [[ ${PRORES_PIXELS:-0} == 1 ]]; then
    python3 -B ProResAudioTests/decoded.py "$out"
fi
