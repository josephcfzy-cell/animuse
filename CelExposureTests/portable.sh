#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-celshelf.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -p "${1:-$work}"
out=$(cd "${1:-$work}" && pwd)
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{CelXSheet,CelExposureSheet,FileDeskApproval}.swift Animuse/App/AppModel+FileDesk.swift Animuse/AI/StudioFileDesk.swift
cp CelExposureTests/Shelf.swift "$work/main.swift"
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" -o "$work/check" \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport}.swift \
  Animuse/IO/{DocumentLibrary,FileDeskStorage}.swift "$work/main.swift"
"$work/check" "$out"
if [[ ${SHEET_PIXELS:-0} == 1 ]]; then python3 -B CelExposureTests/portable_pixels.py "$out"; fi
