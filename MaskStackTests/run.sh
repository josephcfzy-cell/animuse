#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-mask.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${MASK_OUTPUT:-"$work/proof"}
mkdir -p "$out"
python3 -B RenderTests/check_stencil.py
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/Render/{Renderer,AssetCache,RenderInputs}.swift Animuse/UI/{PropertiesPanel,LayersPanel,MaskStackMenu,GroupCompositeControls}.swift \
    Animuse/App/AppModel+Tier5.swift NativeTests/MaskStackAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/Render/RenderInputs.swift MaskStackTests/main.swift -o "$work/tests"
"$work/tests" "$out"
if [[ ${MASK_PIXELS:-0} == 1 ]]; then python3 -B MaskStackTests/pixels.py "$out"; fi
