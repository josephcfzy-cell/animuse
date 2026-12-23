#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-rigref.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
out=${RIG_REF_OUTPUT:-"$scratch/results"}
flags=(); pixels=()
app=()
if [[ ${RIG_REF_FIXTURE_ONLY:-0} == 1 ]]; then
    flags+=(-D RIG_REF_FIXTURE_ONLY); pixels+=(--source-only)
else
    bash RigReferenceTests/app_host.sh > "$scratch/AppHost.swift"
    app+=("$scratch/AppHost.swift" Animuse/App/AppModel+References.swift Animuse/IO/DocumentLibrary.swift RigReferenceTests/ControllerChecks.swift)
    if [[ ${RIG_REF_RIPPLE:-0} == 1 ]]; then
        flags+=(-D RIG_REF_RIPPLE)
        app+=(Animuse/Core/TimelineRipple.swift Animuse/App/AppModel+TimelineRipple.swift Animuse/Audio/{AudioMixEngine,VoiceSamples}.swift RigReferenceTests/LayerRippleChecks.swift)
    fi
fi
if [[ ${RIG_REF_LEGACY_HTML:-0} == 1 ]]; then pixels+=(--legacy-html-skin); fi
if [[ ${RIG_REF_COMPOSITE:-0} == 1 ]]; then flags+=(-D RIG_REF_COMPOSITE); fi
if [[ "$(uname -s)" == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
sw=${SWIFTC:-swiftc}
"$sw" -swift-version 5 -parse-as-library -module-cache-path "$scratch/modules" -whole-module-optimization -num-threads "${SWIFT_JOBS:-2}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,TraceGuides,JointPatch,LocalRigTools,SmartShapeEdit,PaintStyleEdit,PathFollowEdit,PortableMedia,VectorOutlineEdit,VectorAuthoring,VectorBrush,ContourTools,CurverEdit,PointGroupEdit,ShapeStackEdit,AnimatedLayerIndex,LinkedScenes,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,PointRigEdit,LayerMetadataEdit,FilmExposureRenderer,LayerComps}.swift \
    Animuse/Export/{PSDLayerVisibility,StandaloneSVG,FrameDelivery,FrameBitmap,FrameJPEG,LayerCompArchive}.swift \
    ${app[@]+"${app[@]}"} RigReferenceTests/MaskChecks.swift RigReferenceTests/OverrideChecks.swift RigReferenceTests/LayerOverrideChecks.swift RigReferenceTests/DiscreteOverrideChecks.swift RigReferenceTests/PointOverrideChecks.swift RigReferenceTests/KeyedPointOverrideChecks.swift RigReferenceTests/HandleOverrideChecks.swift RigReferenceTests/main.swift -o "$scratch/test"
"$scratch/test" "$out"
if [[ ${RIG_REF_PIXELS:-0} == 1 ]]; then python3 -B RigReferenceTests/pixels.py "$out" ${pixels[@]+"${pixels[@]}"}; fi
