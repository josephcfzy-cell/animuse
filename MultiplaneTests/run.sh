#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-depth.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${DEPTH_OUTPUT:-"$work/sample"}
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    -o "$work/tests" Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,ZipReader,ZipWriter}.swift MultiplaneTests/main.swift
"$work/tests" "$out"
if [[ ${DEPTH_PIXELS:-0} == 1 ]]; then
    python3 -B MultiplaneTests/pixels.py "$out"
fi
