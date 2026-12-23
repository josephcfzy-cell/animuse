#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/animuse-psd-planes.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
flags=()
if [[ "$(uname -s)" == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
"${SWIFTC:-swiftc}" -parse-as-library -module-cache-path "$scratch/modules" ${flags[@]+"${flags[@]}"} \
  Animuse/Core/PSD.swift PSDImportTests/Planes.swift -o "$scratch/planes"
"$scratch/planes"
