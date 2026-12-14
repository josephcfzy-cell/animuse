#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-layerbatch.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var selectedPoint: PointRef?
    var history = History()
    var documentEpoch = UUID(), selected: UUID?
    var revision = 0
    func selectLayer(_ id: UUID?) { selected = id }
    var pauses = 0
    var writes = 0
    func pause() { pauses += 1 }
    func changed() { writes += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat LayerBatchTests/MarqueeFixture.swift LayerBatchTests/Checks.swift LayerBatchTests/Bucket.swift LayerBatchTests/Marquee.swift LayerBatchTests/LinkedBucket.swift >> "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{LayerBatchSheet,LayerMarqueeSheet,LayersPanel,VectorBucketSheet}.swift
{ echo 'import Foundation'; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$scratch/Errors.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,LayerBatch,LayerMarquee,CanvasSnap,VectorBucket,BucketTopology,BucketCanvas,VectorTrim,ShapeStackEdit,PointGroupEdit}.swift \
    Animuse/App/{AppModel+LayerMarquee,AppModel+LayerBatch,AppModel+VectorBucket,AppModel+ShapeStack}.swift Animuse/Render/RenderInputs.swift Animuse/Export/StandaloneSVG.swift "$scratch/Errors.swift" "$scratch/main.swift" -o "$scratch/test"
"$scratch/test" "${LAYER_BATCH_OUTPUT:-$scratch}"
