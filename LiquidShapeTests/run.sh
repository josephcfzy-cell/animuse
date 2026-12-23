#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-liquid.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${LIQUID_OUTPUT:-"$work/sample"}
swiftc=${SWIFTC:-swiftc}
"$swiftc" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{PropertiesPanel,LiquidShapeControls,ShapeStackSheet}.swift Animuse/App/AppModel+{Tools,ShapeStack}.swift \
    Animuse/Render/{AssetCache,Renderer,RenderInputs}.swift Animuse/Core/{Project,VectorPointAnimation,HTMExport}.swift
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    -o "$work/tests" Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,ShapeStackEdit,TimelineRipple,LinkedScenes}.swift \
    Animuse/Render/RenderInputs.swift LiquidShapeTests/{ClipInkFixture26,main}.swift
"$work/tests" "$out"
if [[ ${LIQUID_PIXELS:-0} == 1 ]]; then python3 -B LiquidShapeTests/pixels.py "$out"; fi
