#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-mimo-wire.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
"${SWIFTC:-swiftc}" -module-cache-path "$scratch/modules" -swift-version 5 -parse-as-library \
    -D MIMO_WIRE_TESTS Animuse/Audio/MiMoTTS.swift MiMoWireTests/main.swift -o "$scratch/mimo-wire"
"$scratch/mimo-wire"
