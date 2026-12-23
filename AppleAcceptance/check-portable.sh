#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-apple-fixture.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
sources=()
while IFS= read -r -d '' source; do sources+=("$source"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -type f -name '*.swift' ! -name FoundationModelsPlanner.swift -print0
)
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" \
    -j "${SWIFT_JOBS:-2}" -DANIMUSE_PORTABLE_ACCEPTANCE -o "$scratch/probe" ${sources[@]+"${sources[@]}"} \
    Animuse/Audio/VoiceSamples.swift NativeTests/AcceptanceFixture.swift AppleAcceptance/PortableProbe.swift
"$scratch/probe"
