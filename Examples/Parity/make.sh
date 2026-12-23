#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
cd -- "$here/../.."
output=${1:-"$here/Generated"}
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd)
temp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-parity.XXXXXX")
trap 'rm -rf -- "$temp"' EXIT
sources=()
while IFS= read -r -d '' path; do sources+=("$path"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name FoundationModelsPlanner.swift -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -j "${SWIFT_JOBS:-3}" -module-cache-path "$temp/modules" -o "$temp/example" ${sources[@]+"${sources[@]}"} Animuse/Audio/VoiceSamples.swift "$here/main.swift"
"$temp/example" "$output"
