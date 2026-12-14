#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-joint-patch.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var pauses = 0
    var writes = 0
    func pause() { pauses += 1 }
    func changed() { writes += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
awk '/^enum FrameDeliveryProblem:/ {on=1} on {print} on && /^}/ {exit}' Animuse/Export/FrameDelivery.swift >> "$scratch/main.swift"
cat JointPatchTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{JointPatchSheet,LayersPanel}.swift Animuse/Render/AssetCache.swift NativeTests/JointPatchAcceptanceTests.swift Animuse/AI/Studio{Director,DirectorPhrases,Inventory}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,JointPatch,LocalRigTools,PaintStyleEdit,VectorOutlineEdit,AnimatedLayerIndex}.swift \
    Animuse/App/AppModel+JointPatch.swift Animuse/Render/RenderInputs.swift Animuse/Export/StandaloneSVG.swift "$scratch/main.swift" -o "$scratch/test"
output="${PATCH_OUTPUT:-$scratch}"
mkdir -p "$output"
"$scratch/test" "$output"
if [[ ${PATCH_PIXELS:-0} = 1 ]]; then python3 -B JointPatchTests/pixels.py "$output"; fi
