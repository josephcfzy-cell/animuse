#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-geometry.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="$work/clang"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var documentEpoch = UUID()
    var revision = 0
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var selectedLayer: UUID?
    var history = History()
    func changed() { revision += 1 }
    func selectLayer(_ id: UUID?) { selectedLayer = id }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
cat GeometryPresetTests/main.swift >> "$work/main.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,GeometryPreset,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,FilmExposureRenderer,PortableMedia}.swift \
    Animuse/Export/{FrameDelivery,FrameBitmap,FrameJPEG,StandaloneSVG,LayerCompArchive}.swift \
    Animuse/Core/LayerComps.swift Animuse/App/AppModel+GeometryPreset.swift "$work/main.swift" -o "$work/test"
"$work/test" "${ANIMUSE_GEOMETRY_OUTPUT:-$work}"
