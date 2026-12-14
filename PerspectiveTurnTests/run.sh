#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-turn.XXXXXX")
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
    func pause() { paused = true }
    func scrub(to time: Double) { currentTime = time }
    func selectBone(_ id: UUID?) { selected = id }
    func changed() { revisions += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat PerspectiveTurnTests/Checks.swift >> "$scratch/main.swift"
# Reuse just the original vector character and landscape, without pulling
# in that suite's standalone test entry points or hand-authored animation.
sed '/^    mutating func build()/,$d' NestedRigTests/Courier.swift > "$scratch/Courier.swift"
echo '}' >> "$scratch/Courier.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{PerspectiveTurnSheet,RigSetsSheet}.swift Animuse/App/AppModel+PerspectiveTurn.swift \
    NativeTests/PerspectiveTurnAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,PerspectiveTurn}.swift \
    Animuse/Core/GroundedGait.swift Animuse/Audio/{VoiceSamples,AudioMixEngine}.swift \
    Animuse/App/AppModel+PerspectiveTurn.swift PerspectiveTurnTests/{Fox,MotionCourier}.swift \
    "$scratch/Courier.swift" "$scratch/main.swift" -o "$scratch/test"
out="${TURN_OUTPUT:-$scratch}"
mkdir -p "$out"
"$scratch/test" "$out"
if [[ "${TURN_PIXELS:-0}" == 1 ]]; then
    if [[ -z "${TURN_INPUT_REVIEWED:-}" ]]; then python3 -B PerspectiveTurnTests/pixels.py "$out"; fi
    python3 -B PerspectiveTurnTests/motion_pixels.py "$out"
fi
