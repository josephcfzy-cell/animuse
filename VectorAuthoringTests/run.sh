#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-ink.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="$work/clang"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var documentEpoch = UUID()
    var revision = 0
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    var inputActive = false, isPlaying = false
    var activeCanvasSnap: CanvasSnap.Preset = .off
    var canvasSnapForStage: CanvasSnap.Preset = .off
    var selectedPoint:PointRef?
    var pointGrabOffset = Vec2.zero
    enum Selection { case none, layer(UUID) }
    enum PointMode { case move, insert, delete }
    var selection = Selection.none
    var pointMode = PointMode.move
    var pose:Pose { Pose(project:project,time:currentTime) }
    var selectedLayer:Layer? { if case let .layer(id) = selection { return project.layer(id) }; return nil }
    var notice = ""
    let usePointGuide = false
    var pointSnapDrag: CanvasSnap.PointDrag?
    var pointSnapAxis = CanvasSnap.Axis.xy
    var correctPointPoseLayer: UUID?
    func showToast(_ text:String,error:Bool) { notice = text }
    func pick(_ q:Vec2) { beginPointEdit(at:q,tolerance:0.1) }
    func drag(_ q:Vec2) { movePointEdit(to:q) }
    func changed() { revision += 1 }
    func pause() { paused = true }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
# Exercise the real touch hit-test and drag, not a second point editor.
awk '/^    var editableArt:/ {on=1} /^    func toggleClosePath/ {exit} on {print}' Animuse/App/AppModel+Tools.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
cat VectorAuthoringTests/main.swift VectorAuthoringTests/Junction.swift VectorAuthoringTests/PressureKnots.swift >> "$work/main.swift"
swiftc=${SWIFTC:-swiftc}
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,FilmExposureRenderer,PortableMedia,LayerComps,CurverEdit,VectorAuthoring,PointGroupEdit,VectorBrush,ContourTools,CanvasSnap,LayerBatch,ShapeStackEdit,MohoPreflight}.swift \
    Animuse/Export/{FrameDelivery,FrameBitmap,FrameJPEG,StandaloneSVG,LayerCompArchive}.swift \
    Animuse/App/AppModel+VectorAuthoring.swift "$work/main.swift" -o "$work/test"
out="${ANIMUSE_INK_OUTPUT:-$work}"
"$work/test" "$out"
if [[ "${ANIMUSE_INK_PIXELS:-0}" == 1 ]]; then python3 -B VectorAuthoringTests/pixels.py "$out"; fi
