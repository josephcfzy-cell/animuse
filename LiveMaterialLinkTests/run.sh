#!/usr/bin/env bash
set -euo pipefail
test="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "${NATIVE_SURFACE_ENGINE:-$test/..}" && pwd)"
out="${NATIVE_SURFACE_OUTPUT:-$(mktemp -d)}";mkdir -p "$out";if [[ -z ${NATIVE_SURFACE_OUTPUT:-} ]];then trap 'rm -rf -- "$out"' EXIT;fi
mkdir "$out/build" "$out/result";cd "$root"
{ echo 'import Foundation';sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift;sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$out/build/Profile.swift"
core=(Geometry Keyframes Pose Project RigSets Multiplane PathTools VectorPointAnimation Scene IK PropFactory HTMExport LayerComps ZipWriter ZipReader SVGParser SVGScene SVGScene+Build Editing TimelineEditing CelExposure LinkedScenes AnimatedLayerIndex PortableMedia AutoRigger NativeEnvironmentDetails NativeCharacterDetails NativeSurfaceBinding)
[[ ! -f Animuse/Core/NativeSurfaceLight.swift ]] || core+=(NativeSurfaceLight)
[[ ! -f Animuse/Core/NativeFacialDetails.swift ]] || core+=(NativeFacialDetails)
sources=();for f in "${core[@]}";do sources+=("Animuse/Core/$f.swift");done
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 2 -module-cache-path "$out/build/cache" -parse-as-library "${sources[@]}" Animuse/IO/DocumentLibrary.swift Animuse/App/{FreeSVGStudio,FreeSVGJob}.swift Animuse/Export/StandaloneSVG.swift "$out/build/Profile.swift" "$test/Probe.swift" -o "$out/build/verify"
"$out/build/verify" "$out/result"
python3 -B "$test/pixels.py" "$root" "$out/result"
