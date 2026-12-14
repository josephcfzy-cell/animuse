#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-rigid.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var documentEpoch = UUID()
    var revision = 0
    var pauses = 0
    func pause() { pauses += 1 }
    func changed() { revision += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat RigidStageTests/{Checks,SpringChecks}.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,RigidStage,SpringFollow}.swift \
    Animuse/App/AppModel+PhysicsBakes.swift "$scratch/main.swift" -o "$scratch/test"
out="${RIGID_OUTPUT:-$scratch}"
mkdir -p "$out"
"$scratch/test" "$out"
if [[ "${RIGID_PIXELS:-0}" == 1 ]]; then python3 -B RigidStageTests/pixels.py "$out"; fi
