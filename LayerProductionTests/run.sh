#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-production.XXXXXX")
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
cat LayerProductionTests/Checks.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{LayersPanel,LayerProductionSheets,TimelinePanel}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,LayerMetadataEdit,FilmExposureRenderer}.swift \
    Animuse/App/AppModel+LayerMetadata.swift "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "${LAYER_PRODUCTION_OUTPUT:-$scratch}"
