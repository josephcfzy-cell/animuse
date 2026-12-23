#!/usr/bin/env bash
# Offline transport fixture -> PRODUCTION staged art -> editable project -> static SVG.
# No external API, app build or synthetic raster. New output directory required.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
src="${2:-$here/fixtures/watchkeeper.json}"
src="$(cd "$(dirname "$src")" && pwd)/$(basename "$src")"
out="${1:?usage: bash replay-face.sh NEW-OUTPUT [reply.json]}"
mkdir -- "$out"; out="$(cd "$out" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf -- "$tmp"' EXIT
cd "$here/.."
{ echo 'import Foundation'; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$tmp/FrameProblem.swift"
"${SWIFTC:-swiftc}" -whole-module-optimization -num-threads 2 -parse-as-library -swift-version 5 -module-cache-path "$tmp/cache" -I SequenceColorTests/zshim \
Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,DrawingGuide,VectorBrush,CanvasSnap,LayerBatch,NativeArtMaster,NativeArtRegistration,NativeCharacterDetails,NativeFacialDetails,LayerComps,FilmExposureRenderer}.swift \
Animuse/App/{ArtStudioPortrait,ArtStudioHead,ArtStudioFaceLight,ArtStudioActing,ArtStudioEyeGlass,ArtStudioLakeWind,ArtStudioLakeGrade,ArtStudioConcept,ArtStudioPipeline,ArtStudioTurn}.swift Animuse/App/{ArtStudioAgent,ArtStudioLake}.swift Animuse/Export/StandaloneSVG.swift "$tmp/FrameProblem.swift" ArtStudioTests/ReplayFace.swift -o "$tmp/replay"
"$tmp/replay" "$out" "$src"
cp -- "$src" "$out/reply.json"
