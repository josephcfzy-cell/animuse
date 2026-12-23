#!/usr/bin/env bash
set -euo pipefail
if ! command -v node >/dev/null 2>&1; then
    echo "Node.js is required for the HTML export regression." >&2
    exit 2
fi
cd -- "$(dirname -- "$0")"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-test.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
sources=()
while IFS= read -r -d '' source; do sources+=("$source"); done < <(
    find ../Animuse/Core ../Animuse/Character ../Animuse/AI . ../NativeTests/MannequinFixture.swift \
        ../Animuse/Export/FilmMasterMedia.swift ../Animuse/Export/BatchRenderQueue.swift ../Animuse/Export/BatchCheckpoint.swift \
        -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -type f -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -O -j "${SWIFT_JOBS:-4}" -o "$scratch/AnimuseCoreTests" ${sources[@]+"${sources[@]}"}
"$scratch/AnimuseCoreTests"
