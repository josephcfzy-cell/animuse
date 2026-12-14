#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-nestedrig.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
# Same production mutation controller as RigSetTests. Include the controller,
# not a duplicate implementation; only Apple presentation hooks are stubbed.
sed -n '/^import Foundation$/,/^SWIFT$/p' RigSetTests/run.sh | sed '$d' > "$scratch/main.swift"
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat NestedRigTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{RigSetsSheet,PerspectiveTurnSheet,BonesPanel}.swift \
    Animuse/App/AppModel+{RigSets,PerspectiveTurn}.swift NativeTests/NestedRigAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,PerspectiveTurn}.swift \
    Animuse/Export/PSDLayerVisibility.swift Animuse/App/AppModel+{RigSets,PerspectiveTurn}.swift \
    NestedRigTests/Courier.swift "$scratch/main.swift" -o "$scratch/verify"
out="${NESTED_RIG_OUTPUT:-$scratch}"
mkdir -p "$out"
"$scratch/verify" "$out"
if [[ "${NESTED_RIG_PIXELS:-0}" == 1 ]]; then python3 -B NestedRigTests/pixels.py "$out"; fi
