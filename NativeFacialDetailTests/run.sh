#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
out="$(mktemp -d)"; trap 'rm -rf -- "$out"' EXIT
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library Animuse/Core/NativeFacialDetails.swift NativeFacialDetailTests/Run.swift -o "$out/test"
"$out/test"
