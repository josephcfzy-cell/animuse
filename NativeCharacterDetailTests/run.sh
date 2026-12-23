#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library -module-cache-path "$tmp/cache" Animuse/Core/NativeCharacterDetails.swift NativeCharacterDetailTests/Run.swift -o "$tmp/test"
"$tmp/test"
