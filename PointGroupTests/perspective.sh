#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-D04.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
out="${D04_OUTPUT:-$scratch}"
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedPoint: PointRef?
    var selectedKeys = Set<TimelineKey>()
    var history = History(), paused = false, changes = 0
    func pause() { paused = true }
    func changed() { changes += 1 }
SWIFT
sed -n '/^    func mutate(label:/,/^    }/p' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat PointGroupTests/ProjectiveChecks.swift >> "$scratch/main.swift"
{ echo 'import Foundation'; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$scratch/Errors.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/PointGroupSheet.swift Animuse/AI/{StudioProfessional,StudioProfessionalPhrases}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$scratch/modules" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,PointGroupEdit}.swift \
    Animuse/Export/StandaloneSVG.swift "$scratch/Errors.swift" Animuse/App/AppModel+PointGroup.swift PointGroupTests/ProjectiveFixture.swift "$scratch/main.swift" -o "$scratch/check"
"$scratch/check" "$out"
python3 -B PointGroupTests/projective_pixels.py "$out"
