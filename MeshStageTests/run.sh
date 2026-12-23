#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
out="${MESH_OUTPUT:-$temp/results}"
swift="${SWIFTC:-swiftc}"
flags=()
if [[ $(uname -s) == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
awk 'BEGIN {print "import Foundation"} /^enum (SequenceColor|ExportError):/ {on=1} on {print} /^}/ {on=0}' Animuse/Export/Exporter.swift > "$temp/Types.swift"
cp Animuse/Core/{Geometry,Keyframes,Project,Scene,Multiplane,RigSets,PathTools,VectorPointAnimation,Pose,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,TraceGuides,MeshStage*}.swift "$temp/"
"$swift" -swift-version 5 -j "${SWIFT_JOBS:-2}" -module-cache-path "$temp/modules" -DMESH_SEQUENCE_PNG ${flags[@]+"${flags[@]}"} \
  "$temp"/*.swift Animuse/Export/{SequencePNG,SequenceColor}.swift MeshStageTests/Controller.swift Animuse/App/AppModel+MeshStage.swift MeshStageTests/main.swift -o "$temp/check"
"$temp/check" "$out"
if [[ "${MESH_PIXELS:-0}" == 1 ]]; then python3 -B MeshStageTests/pixels.py "$out"; fi
