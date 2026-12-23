#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-animated.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export TMPDIR="$tmp" XDG_CACHE_HOME="$tmp/cache"
out="${ANIMATED_PROOF:-$tmp/proof}"
mkdir -p "$out" "$XDG_CACHE_HOME"
if [[ -n "$(ls -A "$out")" ]]; then echo "Use an empty ANIMATED_PROOF directory." >&2; exit 2; fi
flags=(-I Tools/FrameRender/C)
if [[ "$(uname -s)" == Linux ]]; then
    flags+=(-Xlinker -l:librsvg-2.so.2 -Xlinker -l:libcairo.so.2 -Xlinker -l:libgobject-2.0.so.0)
else
    read -r -a libraries <<< "$(pkg-config --libs-only-L --libs-only-l librsvg-2.0 cairo gobject-2.0)"
    flags+=(${libraries[@]+"${libraries[@]}"})
fi
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/{Core/AnimEncoders,Export/Exporter,AI/StudioSequence,App/AppModel+StudioHandoff,UI/StudioHandoffSheet}.swift
"$sw" -swift-version 5 -module-cache-path "${ANIMATED_MODULE_CACHE:-$tmp/modules}" -j "${SWIFT_JOBS:-2}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,PSDWriter,AnimEncoders,FilmExposureRenderer}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Tools/FrameRender/SVGHost.swift AnimatedDeliveryTests/{Koi,Checks}.swift -o "$tmp/check"
"$tmp/check" "$out" "$tmp"
python3 -B AnimatedDeliveryTests/verify.py "$out" "$tmp"
