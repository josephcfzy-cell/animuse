#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-local-rig.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cp LocalRigTests/Checks.swift "$scratch/main.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{LocalRigSheet,PinRadiusSheet,RigidBindSheet,FKFollowSheet,LayersPanel,BonesPanel}.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,JointPatch,LocalRigTools,RigidBindEdit,RigVisibility,FKFollowEdit}.swift \
    LocalRigTests/{DelayedFixture,DelayedChecks,BitmapFixture}.swift "$scratch/main.swift" -o "$scratch/test"
out="${RIG_LOCAL_OUTPUT:-$scratch}"
mkdir -p "$out"
"$scratch/test" "$out"
if [[ ${RIG_LOCAL_PIXELS:-0} = 1 ]]; then
  python3 -B LocalRigTests/bitmap_pixels.py "$out/R06"
  python3 LocalRigTests/pixels.py "$out"
  python3 LocalRigTests/delayed_pixels.py "$out/FK14.html"
fi
