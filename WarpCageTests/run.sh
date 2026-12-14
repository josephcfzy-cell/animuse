#!/usr/bin/env bash
set -eo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d /tmp/animuse-warp-cage.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
dest="$work/frames"
if [[ -n "$CAGE_OUTPUT" ]]; then dest=$CAGE_OUTPUT; fi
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
cat WarpCageTests/Checks.swift >> "$work/main.swift"
swiftc=swiftc; jobs=3
if [[ -n "$SWIFTC" ]]; then swiftc=$SWIFTC; fi
if [[ -n "$SWIFT_JOBS" ]]; then jobs=$SWIFT_JOBS; fi
"$swiftc" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{WarpCageSheet,CurverSheet,PropertiesPanel}.swift NativeTests/WarpCageAcceptanceTests.swift
"$swiftc" -swift-version 5 -module-cache-path "$work/modules" -j "$jobs" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,TimelineRipple,AnimatedLayerIndex,TraceGuides,LinkedScenes,CurverEdit,AnimEncoders}.swift \
    Animuse/Render/RenderInputs.swift Animuse/Export/{StandaloneSVG,PSDLayerVisibility}.swift Animuse/App/AppModel+Curver.swift \
    "$work/main.swift" -o "$work/tests"
"$work/tests" "$dest"
if [[ "$CAGE_PIXELS" == 1 ]]; then python3 -B WarpCageTests/pixels.py "$dest"; fi
