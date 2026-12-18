#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-live.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
cat >"$tmp/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var documentEpoch = UUID()
    var paused = false
    var revision = 0
    func pause() { paused = true }
    func scrub(to time: Double) { currentTime = time }
    func changed() { revision += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >>"$tmp/main.swift"
echo '}' >>"$tmp/main.swift"
awk '/^public enum ColorNames / {on=1} on {print} on && /^}/ {exit}' Animuse/AI/SceneActions.swift >> "$tmp/main.swift"
echo 'enum ActionApplier {' >>"$tmp/main.swift"
awk '/^    static func isBodyColour/ {on=1} on {print} on && /^    }/ {exit}' Animuse/AI/SceneActions.swift >> "$tmp/main.swift"
echo '}' >>"$tmp/main.swift"
cat FacePerformanceTests/Checks.swift >>"$tmp/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{FacePerformanceSheet,AIPanel}.swift Animuse/App/{PerformanceMonitor,PerformanceInputs}.swift UITests/FacePerformanceUITests.swift
# This intentionally uses the actual AppModel commit and history logic. It does
# not replace ARKit or GameController with a "passed" device test on Linux.
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,SVGParser,FacePerformance}.swift \
    Animuse/Character/SampleProject.swift NativeTests/MannequinFixture.swift Animuse/App/{AppModel+FacePerformance,AppModel+ActionInstances}.swift "$tmp/main.swift" -o "$tmp/test"
"$tmp/test" "${PERFORMANCE_OUTPUT:-$tmp}"
python3 FacePerformanceTests/pixels.py "${PERFORMANCE_OUTPUT:-$tmp}"
