#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-composed-mask.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${COMPOSITE_MASK_OUTPUT:-"$work/proof"}
mkdir -p "$out"
sw=${SWIFTC:-swiftc}
"$sw" -swift-version 5 -module-cache-path "${SWIFT_MODULE_CACHE:-$work/modules}" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/Render/RenderInputs.swift CompositedMaskTests/{Projected,main}.swift -o "$work/tests"
"$work/tests" "$out"
if [[ ${COMPOSITE_MASK_PIXELS:-0} == 1 ]]; then
    python3 -B CompositedMaskTests/pixels.py "$out"
    python3 -B CompositedMaskTests/projected_pixels.py "$out"
fi
