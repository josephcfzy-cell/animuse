#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-cels.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -p "${1:-$work}"
out=$(cd "${1:-$work}" && pwd)
sources=()
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{CelXSheet,CelExposureSheet}.swift UITests/CelExposureUITests.swift
while IFS= read -r -d '' path; do sources+=("$path"); done < <(
  # The AI sources reach three Export types (master recovery, batch queue and checkpoints).
find Animuse/Core Animuse/Character Animuse/AI \
    Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift -name '*.swift' ! -name FoundationModelsPlanner.swift -print0
)
cat > "$work/main.swift" <<'SWIFT'
import Foundation
enum Tool { case draw, rotate }
enum Selection { case none, layer(UUID), bone(UUID)
    var layerID: UUID? { if case .layer(let id) = self { return id }; return nil }
}
@MainActor final class AppModel {
    var project = Project()
    var history = History()
    var selectedKeys = Set<TimelineKey>()
    var selection = Selection.none
    var tool = Tool.rotate
    var currentTime = 0.0
    func pause() {}
    func selectLayer(_ id: UUID) { selection = .layer(id) }
    func scrub(to time: Double) { currentTime = time }
    func showToast(_ error: String, error flag: Bool) {}
    func changed() {}
SWIFT
awk '/^    func mutate\(label:/ {on=1} on { print } on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
awk '/^    func setSwitchIndex\(/ {on=1} on { print } on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
awk '/^    func deleteSelected\(/ {on=1} on { print } on && /^    }/ {exit}' Animuse/App/AppModel+Editing.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
cat CelExposureTests/Checks.swift CelExposureTests/MultiChecks.swift >> "$work/main.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" -o "$work/tests" ${sources[@]+"${sources[@]}"} Animuse/App/AppModel+Cels.swift "$work/main.swift"
"$work/tests" "$out"
node Examples/Cinema/frames.cjs "$out/CelStudy.html" 0 1 2 4 15 20 > "$work/frames.ndjson"
python3 - "$work/frames.ndjson" "$out/cel-frames.json" <<'PY'
import json,sys
rows=[json.loads(l) for l in open(sys.argv[1])]
assert [r[0] for r in rows]==[0,1,2,4,15,20]
expected=json.load(open(sys.argv[2]))
all_cels={x for items in expected for x in items}
for row, visible in zip(rows, expected):
    actual={k for k in all_cels if row[1].get(k,{}).get("opacity","1")=="1"}
    assert actual==set(visible), (row[0],actual,visible)
assert len({tuple(f) for f in expected})>=4
print("PASS 60Hz HTML player follows the 120Hz authoring grid at every sampled beat")
PY
if [[ ${SHEET_PIXELS:-0} == 1 ]]; then python3 -B CelExposureTests/pixels.py "$out"; fi
