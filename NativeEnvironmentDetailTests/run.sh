#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname "$0")/.."
out=${1:-$(mktemp -d)}
mkdir -p "$out"
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library Animuse/Core/NativeEnvironmentDetails.swift NativeEnvironmentDetailTests/Run.swift -o "$out/recipe-check"
"$out/recipe-check" "$out"
probe=${ART_PIPELINE_PROBE:-"$out/probe"}
if [[ -z "${ART_PIPELINE_PROBE:-}" ]];then bash ArtPipelineTests/build-probe.sh "$probe";fi
for kind in reflectionRuns woodGrain rainVeil;do
  mkdir "$out/$kind"
  "$probe" "$out/$kind.svg" "$out/$kind" 480 320 surface accept
done
python3 NativeEnvironmentDetailTests/pixels.py "$out"
