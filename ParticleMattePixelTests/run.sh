#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-matte-pixel.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${PARTICLE_MATTE_OUTPUT:-"$work/proof"}
mkdir -p "$out"
sw=${SWIFTC:-swiftc}
"$sw" -swift-version 5 -module-cache-path "${SWIFT_MODULE_CACHE:-$work/modules}" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/Render/RenderInputs.swift ParticleMattePixelTests/main.swift -o "$work/tests"
"$work/tests" "$out"
if [[ ${PARTICLE_MATTE_PIXELS:-0} == 1 ]]; then python3 -B ParticleMattePixelTests/pixels.py "$out"; fi
