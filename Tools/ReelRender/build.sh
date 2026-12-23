#!/usr/bin/env bash
set -euo pipefail
out="${1:-./animuse-reel}"
case "$out" in /*) ;; *) out="$PWD/$out";; esac
cd -- "$(dirname -- "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-reel.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
flags=(-D ANIMUSE_REEL_CLI -I Tools/FrameRender/C)
if [[ "$(uname -s)" == Linux ]]; then
    flags+=(-Xlinker -l:librsvg-2.so.2 -Xlinker -l:libcairo.so.2 -Xlinker -l:libgobject-2.0.so.0)
else
    pkg-config --atleast-version=2.46 librsvg-2.0 || { echo 'Requires librsvg 2.46+ and Cairo.' >&2; exit 2; }
    read -r -a libs <<< "$(pkg-config --libs-only-L --libs-only-l librsvg-2.0 cairo gobject-2.0)"
    flags+=(${libs[@]+"${libs[@]}"})
fi
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    "${REEL_OPTIMIZATION:--O}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipReader,ZipWriter,FilmExposureRenderer,PortableMedia}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG,BatchProjectInput,BatchRenderQueue,BatchCheckpoint,FilmMasterMedia}.swift \
    Animuse/IO/DocumentLibrary.swift Tools/FrameRender/SVGHost.swift Tools/ReelRender/{CLI,Worker}.swift -o "$out"
printf 'Built %s\n' "$out"
