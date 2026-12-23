#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-soundstage.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
sources=()
if [[ "$(uname -s)" == Linux ]]; then sources+=(-I SequenceColorTests/zshim); fi
while IFS= read -r -d '' source; do sources+=("$source"); done < <(
    find Animuse/Core Animuse/Character Animuse/AI Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift ! -name DiagLog.swift -type f -print0
)
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" \
    -j "${SWIFT_JOBS:-2}" -o "$scratch/check" ${sources[@]+"${sources[@]}"} \
    Animuse/Audio/{VoiceSamples,AudioMixEngine,VoiceCueRender,MiMoTTS}.swift SoundStageTests/main.swift
out="$scratch/proof"
if [[ -n "${SOUND_STAGE_OUTPUT:-}" ]]; then
    mkdir -p "$SOUND_STAGE_OUTPUT"
    out=$(mktemp -d "$SOUND_STAGE_OUTPUT/Sound.XXXXXX")
    echo "Sound output: $out"
fi
"$scratch/check" "$out"
python3 SoundStageTests/readback.py "$out"
