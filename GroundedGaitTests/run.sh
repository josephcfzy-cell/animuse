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
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{RigSetsSheet,GroundedGaitSheet}.swift Animuse/App/AppModel+GroundedGait.swift \
    Animuse/Core/GroundedGait.swift NativeTests/GroundedGaitAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,GroundedGait}.swift \
    Animuse/Export/PSDLayerVisibility.swift Animuse/App/AppModel+{RigSets,GroundedGait}.swift \
    StudioChatTests/GaitFixture.swift NestedRigTests/Courier.swift GroundedGaitTests/CourierStride.swift \
    "$scratch/main.swift" -o "$scratch/verify"
out="${GAIT_OUTPUT:-$scratch}"
mkdir -p "$out"
"$scratch/verify" "$out"
if [[ "${GAIT_PIXELS:-0}" == 1 ]]; then python3 -B GroundedGaitTests/pixels.py "$out"; fi
