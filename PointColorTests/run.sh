#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-pointcolor.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${POINT_COLOR_OUTPUT:-"$work/out"}
bash RigReferenceTests/app_host.sh > "$work/AppHost.swift"
flags=()
if [[ "$(uname -s)" == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" -parse-as-library ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,TraceGuides,JointPatch,LocalRigTools,SmartShapeEdit,PaintStyleEdit,PathFollowEdit,PortableMedia,VectorOutlineEdit,VectorAuthoring,VectorBrush,ContourTools,CurverEdit,PointGroupEdit,ShapeStackEdit,AnimatedLayerIndex,LinkedScenes,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,PointRigEdit,LayerMetadataEdit,FilmExposureRenderer,LayerComps,MohoPreflight}.swift \
    Animuse/Export/{PSDLayerVisibility,StandaloneSVG,FrameDelivery,FrameBitmap,FrameJPEG,LayerCompArchive}.swift \
    "$work/AppHost.swift" Animuse/App/{AppModel+References,AppModel+VectorAuthoring}.swift Animuse/IO/DocumentLibrary.swift \
    PointColorTests/Checks.swift -o "$work/test"
"$work/test" "$out"
if [[ ${POINT_COLOR_PIXELS:-0} == 1 ]]; then python3 -B PointColorTests/pixels.py "$out"; fi
