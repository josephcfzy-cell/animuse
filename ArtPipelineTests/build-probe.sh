#!/usr/bin/env bash
set -euo pipefail
here="$(cd -- "$(dirname "$0")" && pwd)"
out="${1:?pass absolute path for the local probe binary}"
case "$out" in /*) ;; *) echo "Use an absolute output path" >&2; exit 2;; esac
work="$(mktemp -d "${TMPDIR:-/tmp}/art-probe-build.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
cd "${ENGINE_ROOT:-"$here/.."}"
{ echo 'import Foundation'
  sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift
  sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift
} > "$work/Declarations.swift"
cp Animuse/Core/{SVGScene,SVGScene+Build}.swift "$work/"
extra=()
if [[ -n "${NATIVE_ART_SOURCE:-}" || -f Animuse/Core/NativeArtMaster.swift ]]; then
  [[ ! -f Animuse/Core/NativeArtRegistration.swift ]] || extra+=(Animuse/Core/NativeArtRegistration.swift)
  extra+=(-DART_MASTER "${NATIVE_ART_SOURCE:-Animuse/Core/NativeArtMaster.swift}" Animuse/Core/VectorBrush.swift "$here/protocol.swift")
fi
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$work/modules" \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,SVGParser}.swift "$work/SVGScene.swift" "$work/SVGScene+Build.swift" \
  Animuse/Core/{Editing,TimelineEditing,CelExposure,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger}.swift \
  Animuse/Export/StandaloneSVG.swift "$work/Declarations.swift" \
  ${extra[@]+"${extra[@]}"} "$here/probe.swift" -o "$out"
