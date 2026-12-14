#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/animuse-master.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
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
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat FilmMasterTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,FilmExposureRenderer,PortableMedia}.swift \
    Animuse/Export/{BatchRenderQueue,BatchCheckpoint,FilmMasterMedia}.swift \
    Animuse/IO/DocumentLibrary.swift Animuse/App/AppModel+FilmMaster.swift "$scratch/main.swift" -o "$1"
