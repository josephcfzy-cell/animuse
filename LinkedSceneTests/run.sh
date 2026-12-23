#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-links.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
# Replace only the UIKit/Metal host. Compile real commands, filesystem, commit,
# history, geometry, package, rig graph and pose evaluation below.
cat > "$scratch/Shell.swift" <<'SWIFT'
import Foundation
enum ProjectStore {
    static let library = DocumentLibrary(directory: FileManager.default.temporaryDirectory.appendingPathComponent("Library"))
}
// Minimal stand-ins for AppModel members the extracted project didSet touches
// (Animuse/App/AppModel.swift: Renderer is the Metal host, replaced here).
final class Renderer {
    static func make() -> Renderer? { Renderer() }
    func projectDidChange() {}
}
struct FilmDubbingHold {}
SWIFT
awk '/^enum Selection:/ {on=1} on {print} on && /^}/ {exit}' Animuse/App/AppModel.swift >> "$scratch/Shell.swift"
cat >> "$scratch/Shell.swift" <<'SWIFT'
@MainActor final class AppModel {
    var docID: String? {
        didSet { if docID != oldValue { unregisterDraftReferenceWindow() } }
    }
    var documentEpoch = UUID() {
        didSet { if documentEpoch != oldValue { unregisterDraftReferenceWindow() } }
    }
    var revision = 0
    private var poseCache: (key: Int, time: Double, pose: Pose)?
    let renderer = Renderer.make()
    var filmDubbingHold: FilmDubbingHold?
SWIFT
sed -n '/^    private var synchronizingLiveRigs /,/^    @Published var currentTime:/p' Animuse/App/AppModel.swift |
  sed '/currentTime:/d; /if filmAgent.hasDrawingHold/d; s/@Published var project: Project {/var project: Project = Project() {/' >> "$scratch/Shell.swift"
cat >> "$scratch/Shell.swift" <<'SWIFT'
    var selection = Selection.none
    var currentTime = 0.0
    var history = History()
    var selectedKeys = Set<TimelineKey>()
    var toast = ""
    struct FilmState { var isRunning = false; var hasDrawingHold = false }
    let savedReferenceWatcher = SavedReferenceWatcher()
    let liveReferenceWindowID = UUID()
    var portableMediaBusy = false, isPlaying = false, inputActive = false, baking = false
    var pendingStudioHandoff: Int?, drag: Int?, strokePoints = [Vec2]()
    var filmAgent = FilmState()
    func changed() { revision += 1; advanceDraftReferenceVersion() }
    func pause() {}
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func selectLayer(_ id: UUID?) { selection = id.map(Selection.layer) ?? .none }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/Shell.swift"
echo '}' >> "$scratch/Shell.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/App/{AppModel+References,AppModel+Documents,AnimuseApp,SavedReferenceRefresh,LiveReferenceDrafts}.swift Animuse/UI/{DocumentSheet,SceneReferencesView,SavedReferenceToggle,LiveDraftReferenceViews}.swift \
    Animuse/Core/{LinkedScenes,Project,Pose}.swift NativeTests/NestedReferencesAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,LinkedScenes,PropFactory,HTMExport,LayerComps,PortableMedia}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    LinkedSceneTests/Astrarium.swift Animuse/App/{AppModel+References,SavedReferenceRefresh,LiveReferenceDrafts}.swift Animuse/IO/DocumentLibrary.swift "$scratch/Shell.swift" LinkedSceneTests/{Checks,SavedReferenceChecks,LiveRigChecks,SavedRigPerformanceChecks,LiveDraftReferenceChecks}.swift -o "$scratch/check"
if [[ ${LINKED_SCENE_PIXELS:-0} == 1 ]]; then
    export LINKED_SCENE_OUTPUT="${LINKED_SCENE_OUTPUT:-$scratch/evidence}"
fi
"$scratch/check" "$@"
if [[ ${LINKED_SCENE_PIXELS:-0} == 1 ]]; then
    python3 -B LinkedSceneTests/pixels.py "$LINKED_SCENE_OUTPUT"
fi
