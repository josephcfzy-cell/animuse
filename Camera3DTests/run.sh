#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-optics.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${CAMERA_OUTPUT:-"$work/results"}
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{CanvasOverlay,MultiplaneControls}.swift Animuse/Render/Renderer.swift UITests/MultiplaneUITests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter,Editing,CelExposure,TimelineEditing,TraceGuides}.swift \
    Camera3DTests/main.swift -o "$work/tests"
"$work/tests" "$out"
if [[ ${CAMERA_PIXELS:-0} == 1 ]]; then
    python3 -B Camera3DTests/pixels.py "$out"
fi
