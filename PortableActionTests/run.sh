#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-action-pack.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var pauses = 0, revisions = 0
    func pause() { pauses += 1 }
    func scrub(to time: Double) { currentTime = time }
    func changed() { revisions += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
printf '}\n' >> "$scratch/main.swift"
cat PortableActionTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{ActionReferencesSheet,PortableActionViews}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,PortableAction}.swift \
    Animuse/App/{AppModel+ActionInstances,AppModel+PortableAction}.swift PortableActionTests/Profile.swift "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "${PACK_FIXTURES:-$scratch}"
