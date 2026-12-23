#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/art-studio-tests.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
"${SWIFTC:-swiftc}" -whole-module-optimization -parse-as-library -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,DrawingGuide,VectorBrush,CanvasSnap,LayerBatch}.swift \
  "${ANIMUSE_ART_MASTER_SOURCE:-Animuse/Core/NativeArtMaster.swift}" Animuse/Core/{NativeArtRegistration,NativeCharacterDetails,NativeFacialDetails}.swift Animuse/App/{ArtStudioAgent,ArtStudioPortrait,ArtStudioHead,ArtStudioFaceLight,ArtStudioActing,ArtStudioEyeGlass,ArtStudioLake,ArtStudioLakeWind,ArtStudioLakeGrade,ArtStudioConcept,ArtStudioPipeline,ArtStudioTurn}.swift ArtStudioTests/{Run,Turns,Revision,Portrait,Head}.swift -o "$tmp/test"
"$tmp/test" "$@"
