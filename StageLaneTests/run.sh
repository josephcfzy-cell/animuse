#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-stage-lanes.XXXXXX")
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
cat StageLaneTests/Checks.swift >> "$scratch/main.swift"
swift="${SWIFTC:-swiftc}"
"$swift" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{StageLanesSheet,LayersPanel,TimelinePanel}.swift NativeTests/StageLaneAcceptanceTests.swift
cp Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,StageLanes,AnimatedLayerIndex,AutoRigger,PortableMedia,MeshStage*,AnimEncoders}.swift "$scratch/"
"$swift" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    "$scratch"/*.swift Animuse/Audio/{AudioMixEngine,VoiceSamples}.swift Animuse/App/AppModel+StageLanes.swift -o "$scratch/test"
output="${LANE_OUTPUT:-$scratch/output}"
mkdir -p "$output"
"$scratch/test" "$output"
if [[ "${LANE_PIXELS:-0}" = 1 ]]; then python3 -B StageLaneTests/pixels.py "$output"; fi
