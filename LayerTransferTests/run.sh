#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-L03.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
output="${ANIMUSE_BRANCH_OUTPUT:-$scratch}"
mkdir -p "$output"
{ echo 'import Foundation'; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$scratch/Errors.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/LayersPanel.swift Animuse/App/{AppModel,AppModel+Chat}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$scratch/modules" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,LayerTransfer}.swift \
    Animuse/Export/StandaloneSVG.swift "$scratch/Errors.swift" LayerBatchTests/MarqueeFixture.swift LayerTransferTests/{Fixture,main}.swift -o "$scratch/check"
"$scratch/check" "$output"
python3 -B LayerTransferTests/pixels.py "$output"
