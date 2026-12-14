#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-actionrefs.XXXXXX")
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
    var toast = ""
    var revisions = 0
    func pause() { paused = true }
    func scrub(to time: Double) { currentTime = time }
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func changed() { revisions += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
awk '/^    func saveAction\(named/ {on=1} /^    func cycleAll/ {on=0} on {print}' Animuse/App/AppModel+Scene.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat ActionReferenceTests/{Checks,SourceFidelity}.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/App/{AppModel+ActionInstances,AppModel+Scene}.swift Animuse/UI/{ActionReferencesSheet,AIPanel}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex}.swift \
    Animuse/Export/PSDLayerVisibility.swift Animuse/App/AppModel+ActionInstances.swift "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "$scratch"
