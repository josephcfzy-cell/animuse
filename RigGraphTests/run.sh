#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-riggraph.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
# Actual editor commands, project mutation history, native evaluation and export.
# Only playback, UIKit selection and storage notifications are replaced on Linux.
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    var selected: UUID?
    var revisions = 0
    var message = ""
    func showToast(_ text: String, error: Bool) { message = text }
    func pause() { paused = true }
    func scrub(to time: Double) { currentTime = time }
    func selectBone(_ id: UUID?) { selected = id }
    func changed() { revisions += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat RigGraphTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/App/{AppModel+ChainIK,AppModel+Editing,AppModel+Tier5}.swift Animuse/UI/{ChainIKSheet,BonesPanel,CanvasOverlay,PropertiesPanel}.swift \
    NativeTests/RigGraphAcceptanceTests.swift UITests/RigGraphUITests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,TraceGuides,JointPatch,LocalRigTools,SmartShapeEdit,PaintStyleEdit,PathFollowEdit,PortableMedia,VectorOutlineEdit,AnimatedLayerIndex,LinkedScenes,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport}.swift \
    Animuse/Export/PSDLayerVisibility.swift Animuse/App/AppModel+ChainIK.swift "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "${PACK_FIXTURES:-$scratch}"
if [[ "${RIG_PIXELS:-0}" == 1 ]]; then
    PYTHONDONTWRITEBYTECODE=1 python3 RigGraphTests/pixels.py "${PACK_FIXTURES:-$scratch}"
fi
