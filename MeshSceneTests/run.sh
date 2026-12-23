#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
out="${MESH_SCENE_OUTPUT:-$temp/results}"
swift="${SWIFTC:-swiftc}"
flags=()
if [[ $(uname -s) == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
awk 'BEGIN {print "import Foundation"} /^enum (SequenceColor|ExportError):/ {on=1} on {print} /^}/ {on=0}' Animuse/Export/Exporter.swift > "$temp/Types.swift"
cp Animuse/Core/{Geometry,Keyframes,Project,Scene,Multiplane,PhotographicDepthEdit,RigSets,PathTools,VectorPointAnimation,Pose,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,TraceGuides,MeshStage*}.swift "$temp/"
"$swift" -swift-version 5 -j "${SWIFT_JOBS:-2}" -module-cache-path "$temp/modules" -DMESH_SEQUENCE_PNG ${flags[@]+"${flags[@]}"} \
  "$temp"/*.swift Animuse/Export/{SequencePNG,SequenceColor}.swift MeshStageTests/Controller.swift Animuse/App/AppModel+MeshStage.swift MeshSceneTests/{UVFixture,ProjectCameraFixture,ProjectCameraNative,MeshDepthFixture,MeshDepthNative,main}.swift -o "$temp/check"
"$temp/check" "$out"
if [[ "${MESH_SCENE_PIXELS:-0}" == 1 ]]; then python3 -B MeshSceneTests/pixels.py "$out"; python3 -B MeshSceneTests/uvpixels.py "$out"; fi
if [[ "${MESH_CAMERA_PIXELS:-0}" == 1 ]]; then python3 -B MeshSceneTests/projectcamera.py "$out/C02-Camera" Native; fi
if [[ "${MESH_DEPTH_PIXELS:-0}" == 1 ]]; then python3 -B MeshSceneTests/meshdepth.py "$out/C06-Depth" Native; fi
