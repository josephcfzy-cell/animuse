#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-moho.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
flags=()
if [[ $(uname -s) == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{MohoExchangeSheet,DocumentSheet}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,PointRigEdit,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,JointPatch,LocalRigTools,SmartShapeEdit,PaintStyleEdit,MohoPreflight,PathFollowEdit,PortableMedia,VectorOutlineEdit}.swift \
    Animuse/Core/{MohoSwitchData,LayerSequencer}.swift Animuse/IO/Moho*.swift MohoExchangeTests/{SwitchChecks,ActionChecks,RailChecks,OverlayChecks,PointRigChecks,StyleChecks,main}.swift -o "$scratch/test"
python3 -B MohoExchangeTests/verify.py "$scratch" "$scratch/test"
