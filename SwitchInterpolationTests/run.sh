#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-switch-morph.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
proof="${SWITCH_OUTPUT:-$work/frames}"
mkdir -p "$proof"
sw="${SWIFTC:-swiftc}"
flags=()
if [[ $(uname -s) == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/{UI/PropertiesPanel,App/AppModel+Scene,Render/Renderer,Render/AssetCache}.swift
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" ${flags[@]+"${flags[@]}"} \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,LayerMetadataEdit,FilmExposureRenderer,LayerComps,PaintStyleEdit}.swift \
  Animuse/Core/{PointRigEdit,AnimatedLayerIndex,JointPatch,LocalRigTools,SmartShapeEdit,MohoPreflight,PathFollowEdit,PortableMedia,VectorOutlineEdit}.swift \
  Animuse/Export/{StandaloneSVG,FrameDelivery,FrameBitmap,FrameJPEG,LayerCompArchive}.swift \
  Animuse/Render/RenderInputs.swift Animuse/Core/MohoSwitchData.swift Animuse/IO/Moho*.swift SwitchInterpolationTests/main.swift -o "$work/test"
"$work/test" "$proof"
if [[ "${SWITCH_PIXELS:-0}" == 1 ]]; then python3 -B SwitchInterpolationTests/pixels.py "$proof"; fi
