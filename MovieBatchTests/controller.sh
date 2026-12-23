#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-delivery-controller.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CACHE_HOME="$tmp/cache"
flags=(-I Tools/FrameRender/C)
if [[ "$(uname -s)" == Linux ]]; then
  flags+=(-Xlinker -l:librsvg-2.so.2 -Xlinker -l:libcairo.so.2 -Xlinker -l:libgobject-2.0.so.0)
else
  read -r -a libs <<< "$(pkg-config --libs-only-L --libs-only-l librsvg-2.0 cairo gobject-2.0)"
  flags+=(${libs[@]+"${libs[@]}"})
fi
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
    -Onone ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG,MovieBatchPlan,MixedDelivery}.swift \
    Tools/FrameRender/{SVGHost,BatchPlan,MovieHost}.swift Animuse/App/AppModel+MixedDelivery.swift MovieBatchTests/Controller.swift \
    -o "$tmp/controller"
"$tmp/controller" "$1" "$2"
python3 -B MovieBatchTests/readback.py "$2/Delivery.zip" "$1"
