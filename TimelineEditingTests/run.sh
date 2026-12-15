#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-timeline.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
# Exercise the actual entry methods and history logic with only UIKit/Metal
# side effects replaced. No source replacement inside the command handlers.
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    func selectBone(_ id: UUID?) {}
    var toast = ""
    var revisions = 0
    func pause() { paused = true }
    func scrub(to time: Double) { currentTime = time }
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func changed() { revisions += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on { print } on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
sed -n '/^    func stepFrames(/,/^    }/p' Animuse/App/AppModel.swift >> "$scratch/main.swift"
sed -n '/^    func setBoneValue(/,/^    }/p' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat TimelineEditingTests/Checks.swift >> "$scratch/main.swift"
cat TimelineEditingTests/Transport.swift >> "$scratch/main.swift"
cat TimelineEditingTests/AutoFreeze.swift TimelineEditingTests/Channels.swift TimelineEditingTests/Sequencer.swift TimelineEditingTests/Paired.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/App/{AppModel,AppModel+Timeline,AppModel+ChainIK,AppModel+Editing}.swift Animuse/UI/{TimelinePanel,TimelineGraphEditor,TimelineColumnSheet,SequenceLayerSheet}.swift \
    Animuse/Core/{TimelineEditing,CelExposure,Keyframes,Scene}.swift UITests/TimelineStudioUITests.swift NativeTests/TimelineRangeAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader}.swift \
    Animuse/Core/{PlaybackClock,PropFactory,HTMExport,AnimatedLayerIndex,LayerSequencer,TimelineRipple,LinkedScenes,PortableMedia,StageLanes}.swift Animuse/Audio/{VoiceSamples,AudioMixEngine}.swift Animuse/Export/PSDLayerVisibility.swift Animuse/App/{AppModel+Timeline,AppModel+ChainIK,AppModel+ActionInstances}.swift "$scratch/main.swift" -o "$scratch/test"
out="${ANIMUSE_CHANNEL_OUTPUT:-$scratch}"
mkdir -p "$out"
ANIMUSE_CHANNEL_OUTPUT="$out" "$scratch/test" "$@"
if [[ ${CHANNEL_PIXELS:-0} == 1 ]]; then python3 -B TimelineEditingTests/channels.py "$out"; fi

if [[ -n "${ANIMUSE_SEQUENCE_PAIRS:-}" ]]; then python3 -B TimelineEditingTests/paired_verify.py "$ANIMUSE_SEQUENCE_PAIRS" "$out"; fi
