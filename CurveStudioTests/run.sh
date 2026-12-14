#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-curves.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
swift="${SWIFTC:-swiftc}"
"$swift" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{TimelinePanel,CurveStudioSheet,CurveStudioCanvas}.swift NativeTests/CurveStudioAcceptanceTests.swift UITests/CurveStudioUITests.swift
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var documentEpoch = UUID()
    var revision = 0, pauses = 0
    func pause() { pauses += 1 }
    func changed() { revision += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat CurveStudioTests/Checks.swift CurveStudioTests/SegmentMotion.swift >> "$scratch/main.swift"
cp Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CurveStudio,CurvePlot,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,StageLanes,AnimatedLayerIndex,AutoRigger,PortableMedia,MeshStage*,AnimEncoders}.swift "$scratch/"
"$swift" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    "$scratch"/*.swift Animuse/App/AppModel+CurveStudio.swift CurveStudioTests/MotionFixture.swift -o "$scratch/test"
output="${CURVES_OUTPUT:-$scratch/output}"
mkdir -p "$output"
"$scratch/test" "$output"
if [[ "${CURVES_PIXELS:-0}" = 1 ]]; then python3 -B CurveStudioTests/pixels.py "$output"; python3 -B CurveStudioTests/motion_pixels.py "$output/T09-Motion"; fi
