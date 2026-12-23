#!/usr/bin/env bash
set -euo pipefail
tests="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "${SURFACE_ENGINE:-$tests/..}" && pwd)"
if [[ -n ${SURFACE_OUTPUT:-} ]];then
  mkdir -p "$SURFACE_OUTPUT"; out="$(cd "$SURFACE_OUTPUT"&&pwd)"
  [[ -z $(ls -A "$out") ]] || { echo 'output must be empty' >&2;exit 2; }
else out=$(mktemp -d);trap 'rm -rf -- "$out"' EXIT; fi
mkdir "$out/build" "$out/result";cd "$root"
{ echo 'import Foundation';sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift;sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift; } > "$out/build/Profile.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 2 -module-cache-path "$out/build/cache" -parse-as-library \
 Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,SVGParser,SVGScene,SVGScene+Build,Editing,TimelineEditing,CelExposure,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger,NativeEnvironmentDetails,NativeCharacterDetails,NativeSurfaceBinding,NativeSurfaceLight,NativeFacialDetails}.swift \
 Animuse/IO/DocumentLibrary.swift Animuse/App/{FreeSVGStudio,FreeSVGJob}.swift Animuse/Export/StandaloneSVG.swift "$out/build/Profile.swift" "$tests/Probe.swift" -o "$out/build/verify"
"$out/build/verify" "$tests/fixtures" "$out/result"
python3 "$tests/check_pixels.py" "$root" "$tests/fixtures" "$out/result"
