#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/art-master-tests.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,DrawingGuide,VectorBrush,CanvasSnap,LayerBatch,NativeArtMaster,NativeArtRegistration}.swift \
  ArtMasterTests/main.swift -o "$tmp/test"
"$tmp/test"
