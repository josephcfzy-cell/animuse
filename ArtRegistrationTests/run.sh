#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/native-seams.XXXXXX");trap 'rm -rf -- "$tmp"' EXIT
{ echo 'import Foundation'; sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift; sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$tmp/Declarations.swift"
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$tmp/cache" \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,Editing,TimelineEditing,CelExposure,LinkedScenes,AnimatedLayerIndex,PortableMedia,VectorBrush,NativeArtMaster,NativeArtRegistration}.swift \
  Animuse/App/{ArtStudioAgent,ArtStudioLake,ArtStudioLakeWind,ArtStudioLakeGrade,ArtStudioConcept,ArtStudioTurn}.swift Animuse/Export/StandaloneSVG.swift "$tmp/Declarations.swift" ArtRegistrationTests/Main.swift -o "$tmp/verify"
"$tmp/verify" "$@"
