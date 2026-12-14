#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-iris.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
dest=${IRIS_OUTPUT:-"$work/frames"}
mkdir -p "$dest"
export TMPDIR="$work"
swiftc=${SWIFTC:-swiftc}
jobs=${SWIFT_JOBS:-3}
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "$jobs" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PhotographicDepthEdit,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    CineIrisTests/{Harbour,main}.swift -o "$work/tests"
"$work/tests" "$dest"
if [[ ${IRIS_PIXELS:-0} == 1 ]]; then python3 -B CineIrisTests/pixels.py "$dest"; fi
