#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-paint.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
swiftc=${SWIFTC:-swiftc}
out=${PAINT_OUTPUT:-"$work/proof"}
"$swiftc" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{PaintStyleSheet,StyleBookSheet,StudioHandoffSheet,PropertiesPanel,LiquidShapeControls}.swift \
  Animuse/Render/{AssetCache,RenderInputs}.swift NativeTests/PaintStyleAcceptanceTests.swift
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" -o "$work/check" \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,AnimatedLayerIndex,TraceGuides,PaintStyleEdit,LayerComps,VectorOutlineEdit,LinkedScenes,MohoPreflight}.swift \
  Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
  Animuse/Render/RenderInputs.swift PaintStyleTests/{StyleLibrary,main}.swift
"$work/check" "$out"
if [[ ${PAINT_PIXELS:-0} == 1 ]]; then
  python3 -B PaintStyleTests/pixels.py "$out"
  python3 -B PaintStyleTests/style_pixels.py "$out"
fi
