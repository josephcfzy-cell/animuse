#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-groups.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${GROUP_OUTPUT:-"$work/proof"}
mkdir -p "$out"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/Render/{Renderer,AssetCache,RenderInputs,MultiplaneCompositor}.swift Animuse/UI/{PropertiesPanel,LayersPanel,MaskStackMenu,GroupCompositeControls}.swift \
    Animuse/App/AppModel+{Tier5,GroupComposite}.swift NativeTests/GroupCompositeAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/Render/RenderInputs.swift GroupCompositeTests/{Lighthouse,MemberMasks,main}.swift -o "$work/tests"
"$work/tests" "$out"
if [[ ${GROUP_PIXELS:-0} == 1 ]]; then
    python3 -B GroupCompositeTests/pixels.py "$out"
    python3 -B GroupCompositeTests/depth_pixels.py "$out"
    python3 -B GroupCompositeTests/member_pixels.py "$out"
    python3 -B GroupCompositeTests/fill_pixels.py "$out"
fi
