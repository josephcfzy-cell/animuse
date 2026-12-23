#!/usr/bin/env bash
set -euo pipefail
out="${1:-./animuse-render}"
case "$out" in /*) ;; *) out="$PWD/$out";; esac
cd -- "$(dirname -- "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-render.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
flags=()
if [[ "${ANIMUSE_SVG_ONLY:-0}" != 1 ]]; then
    flags+=(-I Tools/FrameRender/C)
    if [[ "$(uname -s)" == Linux ]]; then
        flags+=(-Xlinker -l:librsvg-2.so.2 -Xlinker -l:libcairo.so.2 -Xlinker -l:libgobject-2.0.so.0)
    else
        if ! pkg-config --atleast-version=2.46 librsvg-2.0; then
            echo 'Install librsvg 2.46+ and pkg-config, or use ANIMUSE_SVG_ONLY=1.' >&2
            exit 2
        fi
        read -r -a libraries <<< "$(pkg-config --libs-only-L --libs-only-l librsvg-2.0 cairo gobject-2.0)"
        flags+=(${libraries[@]+"${libraries[@]}"})
    fi
fi
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    "${FRAME_OPTIMIZATION:--O}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG,MovieBatchPlan}.swift \
    Tools/FrameRender/{CLI,SVGHost,BatchPlan,MovieHost}.swift -o "$out"
printf 'Built %s\n' "$out"
