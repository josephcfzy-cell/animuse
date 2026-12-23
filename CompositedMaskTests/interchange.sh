#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
    /*) input="$1";;
    "") echo "Provide the projected-pinhole.animuse-pack produced by run.sh" >&2; exit 2;;
    *) input="$PWD/$1";;
esac
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-projected-interchange.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
# ExportOptions is pure data, but shares its source file with the Apple renderer.
{ echo 'import Foundation';
  awk '/^enum ExportFormat:/ {on=1} /^final class Exporter/ {exit} on {print}' Animuse/Export/Exporter.swift;
} > "$work/ExportOptions.swift"
flags=()
if [[ "$(uname -s)" == Linux ]]; then flags=(-I SequenceColorTests/zshim -Xlinker -lz); fi
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "${SWIFT_MODULE_CACHE:-$work/modules}" -j "${SWIFT_JOBS:-2}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,PSD,PSDWriter,CelExposure}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG,GLBExport,FBXExport,PSDLayerVisibility,PSDSequence,StereoDelivery,StereoMovie}.swift \
    "$work/ExportOptions.swift" CompositedMaskTests/Interchange.swift -o "$work/check"
"$work/check" "$input"
