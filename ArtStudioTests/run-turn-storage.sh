#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/art-turn-disk.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
"${SWIFTC:-swiftc}" -D ANIMUSE_ART_TURN_HOST -whole-module-optimization -parse-as-library -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,DrawingGuide,VectorBrush,CanvasSnap,LayerBatch,PortableMedia}.swift \
  "${ANIMUSE_ART_MASTER_SOURCE:-Animuse/Core/NativeArtMaster.swift}" Animuse/Core/NativeArtRegistration.swift Animuse/App/{ArtStudioAgent,ArtStudioLake,ArtStudioLakeWind,ArtStudioLakeGrade,ArtStudioConcept,ArtStudioPipeline,ArtStudioTurn}.swift Animuse/App/ArtStudioTurnStore.swift Animuse/IO/DocumentLibrary.swift ArtStudioTests/TurnDisk.swift -o "$tmp/test"
"$tmp/test"
