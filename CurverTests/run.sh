#!/usr/bin/env bash
set -eo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d /tmp/animuse-curver.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
dest="$work/frames"
if [[ -n "$CURVER_OUTPUT" ]]; then dest=$CURVER_OUTPUT; fi
mkdir -p "$dest"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    var revised = 0
    func pause() { paused = true }
    func changed() { revised += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
awk '/^enum FrameDeliveryProblem:/ {on=1} on {print} on && /^}/ {exit}' Animuse/Export/FrameDelivery.swift >> "$work/main.swift"
cat CurverTests/Checks.swift >> "$work/main.swift"
swiftc=swiftc; jobs=3
if [[ -n "$SWIFTC" ]]; then swiftc=$SWIFTC; fi
if [[ -n "$SWIFT_JOBS" ]]; then jobs=$SWIFT_JOBS; fi
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "$jobs" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,AnimatedLayerIndex,TraceGuides,LinkedScenes,CurverEdit,AnimEncoders,LayerSequencer,SceneComposer,TimelineRipple,StageLanes,PlaybackClock}.swift Animuse/Audio/{VoiceSamples,AudioMixEngine}.swift \
    Animuse/Render/RenderInputs.swift Animuse/Export/{StandaloneSVG,PSDLayerVisibility}.swift Animuse/App/AppModel+Curver.swift \
    "$work/main.swift" -o "$work/tests"
"$work/tests" "$dest"
if [[ "$CURVER_PIXELS" == 1 ]]; then
    python3 -B CurverTests/pixels.py "$dest"
    python3 -B CurverTests/dial_pixels.py "$dest"
    python3 -B CurverTests/shared_pixels.py "$dest"
    python3 -B CurverTests/axis_pixels.py "$dest"
fi
