#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/playback-appearance.XXXXXX"); trap 'rm -rf -- "$tmp"' EXIT
cp PlaybackAppearanceTests/Checks.swift "$tmp/main.swift"
find Animuse/Core Animuse/Character Animuse/AI -type f -name '*.swift' ! -name 'DiagLog.swift' ! -name 'FoundationModelsPlanner.swift' -print0 |
 xargs -0 "${SWIFTC:-swiftc}" -swift-version 5 -I SequenceColorTests/zshim -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-3}" "$tmp/main.swift" PlaybackAppearanceTests/MirrorFixture.swift NativeTests/MannequinFixture.swift -o "$tmp/check"
out="${PLAYBACK_OUTPUT:-$tmp}"; mkdir -p "$out"; "$tmp/check" "$out"
if [[ ${PLAYBACK_PIXELS:-0} == 1 ]]; then python3 PlaybackAppearanceTests/pixels.py "$out"; fi
