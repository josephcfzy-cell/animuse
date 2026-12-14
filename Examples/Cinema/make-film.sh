#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-cinema.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
output=${1:-Examples/Cinema/Generated}
sources=()
while IFS= read -r -d '' file; do sources+=("$file"); done < <(
    find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -type f -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -Onone \
  -j "${SWIFT_JOBS:-3}" -o "$work/cinema" "${sources[@]}" \
  Animuse/Audio/{ShortFilmAudio,ShortFilmScore,VoiceSamples}.swift Examples/Cinema/main.swift
"$work/cinema" Examples/Cinema/Homeward.storyboard.json "$output"
if [[ ${RENDER_MOVIE:-1} == 1 ]]; then
  python3 Examples/Cinema/render.py "$output/Homeward.preview.html" "$output/Homeward.mp4" --jobs "${RENDER_JOBS:-3}"
fi
