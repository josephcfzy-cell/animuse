#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-brush.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
# Use the same lightweight input surface as the existing constrained-pen tests,
# preserving actual tool dispatch, model controller and mutation history.
sed -n '/^import Foundation$/,/^}$/p' PointGroupTests/run.sh | sed '$d' > "$scratch/main.swift"
awk '/^    func mutate\(label:/ { on=1 } on { print } on && /^    }/ { exit }' Animuse/App/AppModel.swift >> "$scratch/main.swift"
awk '/^    func toolBegan/ {on=1} /^    \/\/ MARK: - Weight brush/ {exit} on {print}' Animuse/App/AppModel+Tools.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat BrushTests/Checks.swift BrushTests/Crescent.swift BrushTests/Freehand.swift BrushTests/ImageStamp.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
   Animuse/App/{AppModel,AppModel+Tools,AppModel+VectorBrush}.swift Animuse/UI/{CanvasOverlay,ToolStrip,BrushShelf,VectorBrushInput}.swift \
   NativeTests/VectorBrushAcceptanceTests.swift UITests/BrushShelfUITests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,DrawingGuide,VectorBrush,CanvasSnap,LayerBatch}.swift \
    Animuse/App/AppModel+VectorBrush.swift "$scratch/main.swift" -o "$scratch/test"
out="${BRUSH_OUTPUT:-$scratch}"
"$scratch/test" "$out"
if [[ ${BRUSH_PIXELS:-0} == 1 ]]; then python3 -B BrushTests/pixels.py "$out"; fi
