#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-projected-matte.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
"${SWIFTC:-swiftc}" -DANIMUSE_PROJECTED_MATTE_HOST -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PhotographicDepthEdit,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG,StereoDelivery,StereoMovie}.swift \
    Animuse/Render/RenderInputs.swift NativeTests/ProjectedMatteAcceptanceTests.swift ProjectedMatteTests/main.swift -o "$work/check"
"$work/check"
