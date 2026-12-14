#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-subject-camera.XXXXXX"); trap 'rm -rf -- "$tmp"' EXIT
# Real editSubjectCamera, mutate and History. Only display and playback are replaced.
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false, revisions = 0
    func pause() { paused = true }
    func changed() { revisions += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$tmp/main.swift"
echo '}' >> "$tmp/main.swift"
cat SubjectCameraTests/Checks.swift >> "$tmp/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{MultiplaneControls,SubjectCameraSheet}.swift NativeTests/CameraSubjectAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,TraceGuides,PropFactory,HTMExport,SubjectCameraEdit,PhotographicDepthEdit}.swift \
    Animuse/App/AppModel+SubjectCamera.swift SubjectCameraTests/Projected.swift "$tmp/main.swift" -o "$tmp/run"
out="${SUBJECT_OUTPUT:-$tmp}"; mkdir -p "$out"; "$tmp/run" "$out"
if [[ ${SUBJECT_PIXELS:-0} = 1 ]]; then python3 -B SubjectCameraTests/pixels.py "$out"; fi
if [[ ${SUBJECT_PIXELS:-0} = 1 ]]; then python3 -B SubjectCameraTests/projected_pixels.py "$out"; fi
