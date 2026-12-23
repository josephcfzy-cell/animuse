#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/animuse-batch.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
args=()
if (( $# == 1 || $# > 31 )); then
    echo "usage: bash BatchRenderTests/run.sh [two to 31 ordered .animuse-pack files]" >&2
    exit 2
fi
if (( $# >= 2 )); then
    args=(-D BATCH_PACKAGE_INPUTS "$root/BatchRenderTests/PackInputs.swift"
        "$root/Animuse/Export/BatchProjectInput.swift" "$root/Animuse/IO/DocumentLibrary.swift"
        "$root/Animuse/Audio/VoiceSamples.swift")
    while IFS= read -r -d '' source; do args+=("$source"); done < <(
        find "$root/Animuse/Core" "$root/Animuse/Character" "$root/Animuse/AI" -type f -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -print0)
fi
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library -j "${SWIFT_JOBS:-2}" -module-cache-path "$scratch/modules" \
    "$root/Animuse/Export/BatchRenderQueue.swift" "$root/Animuse/Export/BatchCheckpoint.swift" "$root/Animuse/Export/BatchRecoveryShelf.swift" "$root/BatchRenderTests/main.swift" \
    ${args[@]+"${args[@]}"} -o "$scratch/BatchTests"
"$scratch/BatchTests" "$@"
