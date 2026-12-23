#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-surface.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
out=${SURFACE_PROOF:-$scratch}
mkdir -p "$out"
{ echo 'import Foundation'
  sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift
  sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift
} > "$scratch/Declarations.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/cache" -j "${SWIFT_JOBS:-2}" \
  Animuse/Core/{Geometry,Keyframes,Scene,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,LayerComps,PortableMedia,VectorBrush,NativeArtMaster,NativeArtRegistration}.swift \
  Animuse/Export/StandaloneSVG.swift "$scratch/Declarations.swift" SurfaceTextureTests/main.swift -o "$scratch/check"
"$scratch/check" "$out"
if [[ "${SURFACE_PIXELS:-0}" == 1 ]];then python3 -B SurfaceTextureTests/pixels.py "$out";fi
