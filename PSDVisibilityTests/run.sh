#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-psd-visibility.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -o "$work/tests" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,ZipWriter}.swift Animuse/Export/PSDLayerVisibility.swift PSDVisibilityTests/main.swift
"$work/tests"
