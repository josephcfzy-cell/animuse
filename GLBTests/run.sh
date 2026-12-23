#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/animuse-glb.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
out=${GLB_OUTPUT:-"$work/out"}
mkdir -p "$out"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/Export/{GLBExport,FBXExport}.swift Animuse/UI/{DocumentSheet,GLBExportSheet,StudioHandoffSheet}.swift Animuse/AI/{StudioTool,StudioWorkflow}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,Scene,IK,PropFactory,VectorPointAnimation,PathTools,Editing,TimelineEditing,CelExposure,ZipWriter,ZipReader,HTMExport,LinkedScenes,AnimatedLayerIndex,LayerComps,SmartShapeEdit}.swift Animuse/Export/{GLBExport,FBXExport}.swift GLBTests/main.swift -o "$work/tests"
args=()
if [[ "${GLB_ROBOT:-0}" == 1 ]]; then
    python3 -B GLBTests/robot.py "$work/textures"
    args+=("$work/textures")
fi
"$work/tests" "$out" ${args[@]+"${args[@]}"}
python3 -B GLBTests/readback.py "$out"
if [[ -n "${GLB_VALIDATOR:-}" ]]; then
    node GLBTests/validate.cjs "$GLB_VALIDATOR" "$out"
fi
if [[ "${GLB_BLENDER:-0}" == 1 ]]; then
    blender -b --factory-startup --python-exit-code 1 -t 2 -P GLBTests/blender.py -- "$out"
    blender -b --factory-startup --python-exit-code 1 -t 2 -P GLBTests/blender.py -- --fbx "$out"
fi
if [[ "${GLB_CYCLES:-0}" == 1 ]]; then
    blender -b --factory-startup --python-exit-code 1 -t 2 -P GLBTests/render_contours.py -- "$out"
fi
