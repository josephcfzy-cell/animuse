#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-ink.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${INK_OUTPUT:-"$work/sample"}
swiftc=${SWIFTC:-swiftc}
{ echo 'import Foundation'; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$work/Errors.swift"
"$swiftc" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{PropertiesPanel,InkStrokeControls}.swift Animuse/App/AppModel+Tools.swift \
    Animuse/Render/{AssetCache,Renderer,RenderInputs}.swift Animuse/Core/{Project,VectorPointAnimation,HTMExport}.swift
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    -o "$work/tests" Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,AnimatedLayerIndex,TraceGuides,LinkedScenes}.swift \
    Animuse/Core/{PlaybackClock,LayerSequencer,TimelineRipple,StageLanes,TimelineFinder,MohoPreflight}.swift \
    Animuse/Audio/{VoiceSamples,AudioMixEngine}.swift Animuse/Export/PSDLayerVisibility.swift \
    Animuse/Render/RenderInputs.swift Animuse/Export/StandaloneSVG.swift "$work/Errors.swift" InkStrokeTests/{Flow21,main}.swift
"$work/tests" "$out"
if [[ ${INK_PIXELS:-0} == 1 ]]; then
    python3 -B InkStrokeTests/pixels.py "$out"
    python3 -B InkStrokeTests/flow_pixels.py "$out/D11-D18"
fi
