#!/usr/bin/env bash
# Native Swift core only. Optional private master+replacement after the output directory.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/art-pressure.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out="${1:-$work/results}"; mkdir -p "$out"
{ echo 'import Foundation'
  sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift
  sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift
} > "$work/Declarations.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$work/modules" \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,SVGParser,SVGScene,SVGScene+Build,Editing,TimelineEditing,CelExposure,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger,VectorBrush,NativeArtMaster,NativeArtRegistration}.swift \
  Animuse/Export/StandaloneSVG.swift "$work/Declarations.swift" ArtPressureTests/main.swift -o "$work/check"
if [[ -n "${PEN_BINARY:-}" ]]; then cp "$work/check" "$PEN_BINARY"; fi
"$work/check" "$out" "${@:2}"
python3 -B ArtPressureTests/pixels.py "$out"
