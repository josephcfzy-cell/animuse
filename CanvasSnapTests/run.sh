#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-snap.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{CanvasOverlay,ContentView,ToolStrip,LayersPanel}.swift Animuse/App/{AppModel,AppModel+CanvasSnap,AppModel+Tools,AppModel+Editing}.swift
{
  echo 'import Foundation'
  sed -n '/^enum Selection:/,/^enum Panel:/{ /^enum Panel:/!p; }' Animuse/App/AppModel.swift
  echo 'extension AppModel {'
  sed -n '/^    var canvasSnapForStage:/,/^    var activeDrawingGuide:/{ /^    var activeDrawingGuide:/!p; }' Animuse/App/AppModel.swift
  sed -n '/^    struct ViewState {/,/^    }/p; /^    func viewState(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    func toolBegan(/,/^    \/\/ MARK: - Freehand/p; /^    var editableArt:/,/^    func toggleClosePath(/{ /^    func toggleClosePath(/!p; }' Animuse/App/AppModel+Tools.swift
  echo '}'
} > "$scratch/Dispatcher.swift"
"${SWIFTC:-swiftc}" -D CANVAS_SNAP_CONTROLLER -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,CanvasSnap,LayerBatch,FilmExposureRenderer,DrawingGuide}.swift \
    CanvasSnapTests/ControllerHost.swift "$scratch/Dispatcher.swift" CanvasSnapTests/main.swift -o "$scratch/test"
"$scratch/test" "${CANVAS_SNAP_OUTPUT:-$scratch}"
if [[ ${CANVAS_SNAP_PIXELS:-0} == 1 ]]; then python3 -B CanvasSnapTests/pixels.py "${CANVAS_SNAP_OUTPUT:-$scratch}"; fi
if [[ ${CANVAS_SNAP_PROJECTED_PIXELS:-0} == 1 ]]; then python3 -B CanvasSnapTests/projected_pixels.py "${CANVAS_SNAP_OUTPUT:-$scratch}"; fi
