#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-gait.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
# Compile the actual controller and mutation history. Stub only editor event
# delivery, UIKit selection, and persistence notifications on the host.
sed -n '/^import Foundation$/,/^SWIFT$/p' RigSetTests/run.sh | sed '$d' > "$scratch/main.swift"
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat GroundedGaitTests/Checks.swift >> "$scratch/main.swift"
# Planner.swift (pulled in with the AI sources below) only touches DiagLog for an
# opt-in diagnostics brief; the real DiagLog persists under the user's document
# directory, which this host never touches. Same inert stand-in as FilmAgentTests.
cat > "$scratch/DiagLogStub.swift" <<'SWIFT'
enum DiagLog {
    static func note(_ category:String,_ message:String) {}
    static func error(_ category:String,_ message:String) {}
    static func step(_ category:String,_ message:String) {}
    static func redacted(_ text:String) -> String { "" }
}
SWIFT
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{RigSetsSheet,GroundedGaitSheet}.swift Animuse/App/AppModel+GroundedGait.swift \
    Animuse/Core/GroundedGait.swift NativeTests/GroundedGaitAcceptanceTests.swift
# Compile the whole engine rather than a hand-picked file list: the AI sources reach most of Core.
core=()
while IFS= read -r -d '' f; do core+=("$f"); done < <(find Animuse/Core Animuse/Character \
    Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift \
    -name '*.swift' ! -name DiagLog.swift -print0)
ai=()
while IFS= read -r -d '' f; do ai+=("$f"); done < <(find Animuse/AI -name '*.swift' ! -name FoundationModelsPlanner.swift -print0)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    ${core[@]+"${core[@]}"} ${ai[@]+"${ai[@]}"} \
    Animuse/Export/PSDLayerVisibility.swift Animuse/App/AppModel+{RigSets,GroundedGait}.swift \
    StudioChatTests/GaitFixture.swift NestedRigTests/Courier.swift GroundedGaitTests/CourierStride.swift \
    "$scratch/main.swift" "$scratch/DiagLogStub.swift" -o "$scratch/verify"
out="${GAIT_OUTPUT:-$scratch}"
mkdir -p "$out"
"$scratch/verify" "$out"
if [[ "${GAIT_PIXELS:-0}" == 1 ]]; then python3 -B GroundedGaitTests/pixels.py "$out"; fi
