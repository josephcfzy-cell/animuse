#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-curved.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
proof="${CURVE_PARTICLE_OUTPUT:-$work/frames}"
mkdir -p "$proof"
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/PropertiesPanel.swift Animuse/App/AppModel+Scene.swift Animuse/AI/StudioBatchEdit.swift
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
 Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,LayerMetadataEdit,FilmExposureRenderer,LayerComps,PaintStyleEdit,VectorOutlineEdit}.swift \
 Animuse/Export/{StandaloneSVG,FrameDelivery,FrameBitmap,FrameJPEG,LayerCompArchive}.swift \
 CurveParticleTests/main.swift -o "$work/test"
"$work/test" "$proof"
if [[ "${PARTICLE_PIXELS:-0}" == 1 ]]; then python3 -B CurveParticleTests/pixels.py "$proof"; fi
