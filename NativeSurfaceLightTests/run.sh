#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname "$0")/.."
out=${1:-$(mktemp -d)}
mkdir -p "$out"
out="$(cd "$out" && pwd)"
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library Animuse/Core/NativeSurfaceLight.swift NativeSurfaceLightTests/Run.swift -o "$out/recipes"
"$out/recipes" "$out"
probe=${NATIVE_SURFACE_LIGHT_PROBE:-"$out/probe"}
if [[ -z "${NATIVE_SURFACE_LIGHT_PROBE:-}" ]];then bash NativeSurfaceLightTests/build-probe.sh "$probe";fi
for k in formWash celPlanes edgeSheen continuousForm;do for dir in right left;do
  name="$k-$dir";mkdir "$out/$name"
  "$probe" "$out/$name.svg" "$out/$name" 360 300 glaze accept
  if [[ "$k" == "continuousForm" ]];then "$probe" --edit-gradient "$out/$name";fi
done;done
python3 NativeSurfaceLightTests/pixels.py "$out"
