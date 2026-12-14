#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-follow.XXXXXX"); trap 'rm -rf -- "$work"' EXIT
export XDG_CACHE_HOME="$work/cache"; mkdir -p "$XDG_CACHE_HOME"
cat >"$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project(), currentTime = 0.0, selectedKeys = Set<TimelineKey>()
    var history = History(), pauses = 0, writes = 0
    func pause() { pauses += 1 }
    func changed() { writes += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
cat PathFollowTests/Checks.swift >> "$work/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{PathFollowSheet,LayersPanel}.swift NativeTests/PathFollowAcceptanceTests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Pose,IK,TimelineEditing,Editing,LinkedScenes,AnimatedLayerIndex,TimelineRipple,CelExposure,ShapeStackEdit,PathFollowEdit,LayerBatch,HTMExport,PropFactory,ZipWriter,ZipReader,SmartShapeEdit,CurverEdit,LayerComps}.swift Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/App/AppModel+PathFollow.swift PathFollowTests/Tide.swift "$work/main.swift" -o "$work/test"
out="${PATH_FOLLOW_OUTPUT:-$work}"; mkdir -p "$out"
"$work/test" "$out"
if [[ ${PATH_FOLLOW_PIXELS:-0} == 1 ]]; then python3 PathFollowTests/pixels.py "$out"; fi
