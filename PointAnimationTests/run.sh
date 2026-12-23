#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-points.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${POINT_OUTPUT:-"$work/sample"}
# Linux does not ship SwiftUI. Bind the production drag handlers to a small
# session and leave all geometry, pose, cache inputs and pack code unmodified.
cat > "$work/Session.swift" <<'SWIFT'
import Foundation
enum Selection { case layer(UUID), none }
enum PointMode { case move, insert, delete }
final class Session {
    var project = Project()
    var selection: Selection = .none
    var selectedPoint: PointRef?
    var pointGrabOffset = Vec2.zero
    var currentTime: Double = 0
    var pointMode: PointMode = .move
    // The sail fixture exercises free drags in the points tool. Keep the
    // real snap types and handlers in the build even with the guide off.
    var activeCanvasSnap: CanvasSnap.Preset = .off
    var pointSnapAxis: CanvasSnap.Axis = .xy
    var pointSnapDrag: CanvasSnap.PointDrag?
    var correctPointPoseLayer: UUID?
    var usePointGuide: Bool { pointMode == .move && activeCanvasSnap != .off }
    var documentEpoch = UUID()
    var revision = 0
    var isPlaying = false
    var toast = ""
    var selectedLayer: Layer? { if case .layer(let id) = selection { return project.layer(id) }; return nil }
    var pose: Pose { Pose(project: project, time: currentTime) }
    func pause() { isPlaying = false }
    func showToast(_ msg: String, error: Bool = false) { toast = msg }
    func mutate(label: String = "", _ edit: (inout Project) -> Void) { edit(&project) }
    func drag(_ start: Vec2, _ end: Vec2) {
        beginPointEdit(at: start, tolerance: 5)
        movePointEdit(to: end)
        selectedPoint = nil
    }
SWIFT
awk '/^    var editableArt:/ {on=1} /^    \/\/ MARK: - Constraints/ {exit} on {print}' \
    Animuse/App/AppModel+Tools.swift >> "$work/Session.swift"
echo '}' >> "$work/Session.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{PointAnimationControls,CanvasOverlay,PropertiesPanel}.swift \
    Animuse/App/{AppModel,AppModel+Tools}.swift Animuse/Render/{AssetCache,Renderer}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    -o "$work/tests" Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,CanvasSnap,LayerBatch,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter}.swift \
    Animuse/Render/RenderInputs.swift "$work/Session.swift" PointAnimationTests/main.swift
"$work/tests" "$out"
if [[ ${POINT_PIXELS:-0} == 1 ]]; then python3 -B PointAnimationTests/pixels.py "$out"; fi
