#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-mouth.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out="${MOUTH_OUTPUT:-$work}"
mkdir -p "$out"
export TMPDIR="$work"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var documentEpoch = UUID()
    var revision = 0
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    func changed() { revision += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
cat MouthCorrectionTests/Checks.swift >> "$work/main.swift"
swift="${SWIFTC:-swiftc}"
"$swift" -frontend -parse -target arm64-apple-ios17.0 Animuse/{UI/{ExportPanel,MouthCorrectionSheet},Audio/LipSync,App/AppModel+{Documents,IO,Speech,FilmWorkflow,MouthCorrection}}.swift
"$swift" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,FilmExposureRenderer,MouthCorrection,MouthTrack,Visemes}.swift \
    Animuse/App/AppModel+MouthCorrection.swift Animuse/Audio/{AudioEnvelope,VoiceSamples}.swift \
    "$work/main.swift" -o "$work/test"
python3 MouthCorrectionTests/fixture.py "$work/voice.wav"
"$work/test" "$work/voice.wav" "$out"
python3 MouthCorrectionTests/verify.py "$out"
