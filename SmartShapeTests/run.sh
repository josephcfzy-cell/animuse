#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d /tmp/animuse-smart-shape.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
dest="${SMART_SHAPE_OUTPUT:-$work/frames}"
mkdir -p "$dest"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    var documentEpoch = UUID()
    var revision = 0
    func pause() { paused = true }
    func changed() { revision += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
awk '/^enum FrameDeliveryProblem:/ {on=1} on {print} on && /^}/ {exit}' Animuse/Export/FrameDelivery.swift >> "$work/main.swift"
cat SmartShapeTests/Checks.swift SmartShapeTests/Koi.swift SmartShapeTests/Take.swift SmartShapeTests/Paint.swift SmartShapeTests/LensFixture.swift SmartShapeTests/Lens.swift SmartShapeTests/ScopedPaint25.swift >> "$work/main.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,AnimatedLayerIndex,TraceGuides,LinkedScenes,CurverEdit,ShapeStackEdit,SmartShapeEdit}.swift \
  Animuse/Core/{PaintStyleEdit,VectorOutlineEdit,PointGroupEdit,ContourTools,VectorAuthoring,VectorBrush,VectorTrim,VectorBucket,BucketCanvas,BucketTopology}.swift \
  SmartShapeTests/ScopedFixture25.swift \
  Animuse/Render/RenderInputs.swift Animuse/Export/{StandaloneSVG,PSDLayerVisibility}.swift Animuse/App/AppModel+SmartDial.swift \
  "$work/main.swift" -o "$work/tests"
"$work/tests" "$dest"
if [[ "${SMART_SHAPE_PIXELS:-0}" == 1 ]]; then
  python3 -B SmartShapeTests/pixels.py "$dest"
  python3 -B SmartShapeTests/paint_pixels.py "$dest"
  python3 -B SmartShapeTests/lens_pixels.py "$dest"
  python3 -B SmartShapeTests/scoped_pixels25.py "$dest"
fi
