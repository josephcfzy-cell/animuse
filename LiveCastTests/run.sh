#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-cast.XXXXXX")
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
cat LiveCastTests/Checks.swift LiveCastTests/MonitorChecks.swift >>"$tmp/main.swift"
# Type-check and execute the real presentation state machine, changing only
# Apple-only imports. The adapter doubles never assert physical compatibility.
sed -e '/^import UIKit$/d' -e '/^import Combine$/d' Animuse/App/LiveCastMonitor.swift >"$tmp/Presenter.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{FacePerformanceSheet,AIPanel,LiveCastSheet}.swift Animuse/App/{PerformanceMonitor,PerformanceInputs,LiveCastMonitor}.swift UITests/{FacePerformanceUITests,LiveCastUITests}.swift
# This intentionally uses the actual AppModel commit and history logic. It does
# not replace ARKit or GameController with a "passed" device test on Linux.
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,SVGParser,FacePerformance,LiveCast,LiveCastExchange}.swift \
    Animuse/Character/SampleProject.swift NativeTests/MannequinFixture.swift Animuse/App/{AppModel+FacePerformance,AppModel+ActionInstances,AppModel+LiveCast}.swift LiveCastTests/Adapters.swift "$tmp/Presenter.swift" "$tmp/main.swift" -o "$tmp/test"
"$tmp/test" "${LIVECAST_OUTPUT:-$tmp}"
python3 LiveCastTests/pixels.py "${LIVECAST_OUTPUT:-$tmp}"
