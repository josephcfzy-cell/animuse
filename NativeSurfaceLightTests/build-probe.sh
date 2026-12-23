#!/usr/bin/env bash
set -euo pipefail
here="$(cd -- "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
# Reuse the exact common build's dependency list and strict import checks; append one
# extra command to a temporary test entry point. No production source is rewritten.
cp "$root/ArtPipelineTests/"{build-probe.sh,protocol.swift} "$work/"
sed 's/^@main enum ArtPipelineProbe/enum ArtPipelineProbe/' "$root/ArtPipelineTests/probe.swift" > "$work/probe.swift"
cat "$here/GradientEdit.swift" >> "$work/probe.swift"
ENGINE_ROOT="$root" bash "$work/build-probe.sh" "${1:?absolute destination}"
