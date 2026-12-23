#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname "$0")/.."
out=${1:-$(mktemp -d)}
mkdir -p "$out"
out="$(cd "$out" && pwd)"
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library Animuse/Core/NativeSurfaceLight.swift NativeSurfaceLightTests/Run.swift -o "$out/recipes"
"$out/recipes" "$out"
probe=${ART_PIPELINE_PROBE:-"$out/probe"}
if [[ -z "${ART_PIPELINE_PROBE:-}" ]];then bash ArtPipelineTests/build-probe.sh "$probe";fi
for k in formWash celPlanes edgeSheen;do for dir in right left;do
  name="$k-$dir";mkdir "$out/$name"
  "$probe" "$out/$name.svg" "$out/$name" 360 300 glaze accept
done;done
python3 NativeSurfaceLightTests/pixels.py "$out"
