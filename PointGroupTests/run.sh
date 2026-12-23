#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-points.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
// The tool controller is written against iOS, where UIKit re-exports the CoreGraphics
// overlay (CGSize.zero). Sliced into a macOS host it needs the import spelled out.
import CoreGraphics
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    var changes = 0
    func pause() { paused = true }
    func changed() { changes += 1 }
    enum Tool { case draw, weight, scatter, points, move }
    enum Selection {
        case none, layer(UUID)
        var layerID: UUID? { if case .layer(let id) = self { return id }; return nil }
    }
    var tool = Tool.draw
    var selection: Selection = .none
    var documentEpoch = UUID(), revision = 0
    var useVectorBrush = false, brushOnSelection = false
    var vectorBrush = VectorBrush.Recipe()
    var vectorTouch: VectorBrush.Touch?
    func scrub(to t: Double) { currentTime = t }
    var selectedPoint: PointRef?
    var inputActive = false
    var selectedCelTrack: UUID?
    var correctPointPoseLayer: UUID?
    var forceAtStart = 1.0
    var strokePoints = [Vec2]()
    var strokeForces = [Double]()
    var brushColor = "#B7E3FF"
    var brushWidth = 10.0
    var brushSmooth = true
    var brushFill = true
    var brushAppend = false
    var drawingGuide = DrawingGuide.freehand
    var activeDrawingGuide = DrawingGuide.freehand
    var pointSnapDrag: CanvasSnap.PointDrag?
    let activeSnapPreset = CanvasSnap.Preset.off
    var activeCanvasSnap = CanvasSnap.Preset.off
    var canvasSnapForStage: CanvasSnap.Preset { activeSnapPreset }
    let usePointGuide = false
    struct TestView {
        let scale = 2.0
        func world(fromScreen p: Vec2) -> Vec2 { p / scale }
    }
    var pose: Pose { Pose(project: project, time: currentTime) }
    func viewState(pose: Pose, size: CGSize) -> TestView { TestView() }
    func paintWeights(at p: Vec2) {}
    func scatterAt(_ p: Vec2) {}
    func beginPointEdit(at p: Vec2, tolerance: Double) {}
    func movePointEdit(to p: Vec2) {}
    func dragBegan(at p: Vec2, size: CGSize) {}
    func dragChanged(at p: Vec2) {}
    func dragEnded() {}
    func showToast(_ text: String, error: Bool) {}
    func drawInCel(_ shape: VectorShape, root: UUID) { try! CelExposure.append(shape, rootID: root, at: currentTime, in: &project) }
}
SWIFT
# Real command and history, no UIKit or renderer substitution in the geometry.
awk '/^    func mutate\(label:/ { on=1 } on { print } on && /^    }/ { exit }' Animuse/App/AppModel.swift | sed '$d' > "$scratch/mutate"
sed -i.bak '$d' "$scratch/main.swift"
cat "$scratch/mutate" >> "$scratch/main.swift"
printf '    }\n}\n' >> "$scratch/main.swift"
echo 'extension AppModel {' >> "$scratch/main.swift"
awk '/^    func toolBegan/ {on=1} /^    \/\/ MARK: - Weight brush/ {exit} on {print}' Animuse/App/AppModel+Tools.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat PointGroupTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{PointGroupSheet,PointAnimationControls}.swift
src=()
while IFS= read -r -d '' file; do src+=("$file"); done < <(find Animuse/Core Animuse/AI Animuse/Character Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift -print0)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    ${src[@]+"${src[@]}"} Animuse/App/{AppModel+PointGroup,AppModel+VectorBrush}.swift "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "${POINT_GROUP_OUTPUT:-$scratch}"
