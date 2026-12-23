#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
{
    echo 'import Foundation'
    sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift
    sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift
} > "$tmp/Profile.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$tmp/cache" -parse-as-library \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,SVGParser,SVGScene+Build,Editing,TimelineEditing,CelExposure,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger}.swift \
  Animuse/Core/{NativeCharacterDetails,NativeEnvironmentDetails,NativeSurfaceBinding,NativeSurfaceLight,NativeFacialDetails}.swift "${FREE_SVG_SCENE_SOURCE:-Animuse/Core/SVGScene.swift}" Animuse/IO/DocumentLibrary.swift Animuse/App/{FreeSVGStudio,FreeSVGJob}.swift "$tmp/Profile.swift" FreeSVGStudioTests/{Run,SurfaceCases,FaceCases,StudyCases}.swift -o "$tmp/verify"
"$tmp/verify"
