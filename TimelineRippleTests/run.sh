#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-ripple.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
swift="${SWIFTC:-swiftc}"
"$swift" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{TimelinePanel,TimelineRippleSheet,AudioMixerSheet}.swift NativeTests/TimelineRippleAcceptanceTests.swift UITests/TimelineRippleUITests.swift
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var selectedMarker: UUID?
    var history = History()
    var documentEpoch = UUID(), audioRequestID = UUID()
    var revision = 0, pauses = 0, players = 0
    var portableMediaBusy = false
    func pause() { pauses += 1 }
    func changed() { revision += 1 }
    func endMediaWatch() {}
    func attachAudioPlayer() { players += 1 }
    func scrub(to time: Double) { currentTime = min(project.duration, max(0, time)) }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat TimelineRippleTests/Checks.swift >> "$scratch/main.swift"
cp Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,TimelineRipple,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,StageLanes,AnimatedLayerIndex,AutoRigger,PortableMedia,MeshStage*,AnimEncoders}.swift "$scratch/"
"$swift" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    "$scratch"/*.swift Animuse/Audio/{AudioMixEngine,VoiceSamples}.swift Animuse/App/AppModel+TimelineRipple.swift ChainIKTests/LiveTargetFixture.swift -o "$scratch/test"
output="${RIPPLE_OUTPUT:-$scratch/output}"
mkdir -p "$output"
"$scratch/test" "$output"
if [[ "${RIPPLE_PIXELS:-0}" = 1 ]]; then python3 -B TimelineRippleTests/pixels.py "$output"; fi
