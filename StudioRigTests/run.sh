#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-studio-rig.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Pose,IK,ZipWriter}.swift StudioRigTests/main.swift -o "$work/tests"
"$work/tests"
