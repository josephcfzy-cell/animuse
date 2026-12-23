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
# Same host convention as StudioChatTests: the real DiagLog writes into the
# user's Documents directory, so the whole-tree compile replaces it with a
# silent stub instead.
cat >>"$tmp/main.swift" <<'SWIFT'
// Never create or replace a real user's application log from a host run.
enum DiagLog {
    static func redacted(_ input: String) -> String { "" }
    static func note(_ channel: String, _ text: String) {}
    static func error(_ channel: String, _ text: String) {}
    static func step(_ channel: String, _ text: String) {}
}
SWIFT
cat LiveCastTests/Checks.swift LiveCastTests/MonitorChecks.swift >>"$tmp/main.swift"
# Type-check and execute the real presentation state machine, changing only
# Apple-only imports. The adapter doubles never assert physical compatibility.
sed -e '/^import UIKit$/d' -e '/^import Combine$/d' Animuse/App/LiveCastMonitor.swift >"$tmp/Presenter.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{FacePerformanceSheet,AIPanel,LiveCastSheet}.swift Animuse/App/{PerformanceMonitor,PerformanceInputs,LiveCastMonitor}.swift UITests/{FacePerformanceUITests,LiveCastUITests}.swift
# This intentionally uses the actual AppModel commit and history logic. It does
# not replace ARKit or GameController with a "passed" device test on Linux.
# The whole Core/Character/AI tree is compiled, like the sibling hosts, so the
# MannequinFixture demo plan resolves the real PlanSpec/ActionApplier.
sources=()
while IFS= read -r -d '' f; do sources+=("$f"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -type f -name '*.swift' ! -name 'DiagLog.swift' ! -name 'FoundationModelsPlanner.swift' -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
    ${sources[@]+"${sources[@]}"} Animuse/Export/{BatchCheckpoint,BatchRenderQueue,FilmMasterMedia}.swift \
    NativeTests/MannequinFixture.swift Animuse/App/{AppModel+FacePerformance,AppModel+ActionInstances,AppModel+LiveCast}.swift LiveCastTests/Adapters.swift "$tmp/Presenter.swift" "$tmp/main.swift" -o "$tmp/test"
"$tmp/test" "${LIVECAST_OUTPUT:-$tmp}"
python3 LiveCastTests/pixels.py "${LIVECAST_OUTPUT:-$tmp}"
