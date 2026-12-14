#!/usr/bin/env bash
# Offline, deterministic. Uses fake TTS and a temporary app store, but exercises
# the real installShortFilm(), score, mouth tracks, WAV writer and project pack.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-film-mix.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
sources=()
while IFS= read -r -d '' source; do sources+=("$source"); done < <(
    find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -type f -print0
)
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -j "${SWIFT_JOBS:-4}" -module-cache-path "$scratch/modules" \
    "${sources[@]}" Animuse/Audio/{VoiceSamples,AudioEnvelope,ShortFilmAudio,ShortFilmScore,FilmScoreClip}.swift \
    Animuse/App/{AppModel+FilmWorkflow,AppModel+MiMoNarration}.swift \
    FilmAudioTests/{main,MiMoWorkflowTests,ScoreStyleTests}.swift -o "$scratch/FilmAudioTests"
"$scratch/FilmAudioTests"
