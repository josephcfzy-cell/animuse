#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-delivery.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work" XDG_CACHE_HOME="$work/cache"
proof="${FRAME_PROOF:-$work/proof}"
mkdir -p "$proof" "$XDG_CACHE_HOME"
if [[ -n "$(ls -A "$proof")" ]]; then echo "Use an empty FRAME_PROOF directory." >&2; exit 2; fi
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{FrameDeliverySheet,ExportPanel,StudioHandoffSheet,PaintStyleSheet}.swift Animuse/App/AppModel+StudioHandoff.swift NativeTests/FrameDeliveryAcceptanceTests.swift \
    Animuse/App/AppModel+FrameDelivery.swift Animuse/Export/{FrameDelivery,FrameBitmap,FrameJPEG,StandaloneSVG,LayerCompArchive}.swift
# Reuse the actual wire types and the exact anchored regex helper, without
# pulling in unrelated planners and all of StudioChat on the export worker.
{
  sed '/^\/\/\/ The legacy decoder/,$d' Animuse/AI/Planner.swift
  sed -n '/^enum StudioPhrases {/,/^    }/p' Animuse/AI/StudioPhrases.swift
  echo '}'
  sed -n '/^\/\/ BEGIN O07 FIXTURE/,/^\/\/ END O07 FIXTURE/p' StudioChatTests/Suite.swift
  sed -n '/^extension StudioFrames {/,/^}/p' Animuse/App/AppModel+StudioHandoff.swift
} > "$work/Schema.swift"
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,PaintStyleEdit,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,VectorOutlineEdit}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/App/AppModel+FrameDelivery.swift Animuse/AI/{StudioTool,StudioFrames,StudioProRes}.swift "$work/Schema.swift" \
    FrameDeliveryTests/{Host,Profiles,Checks}.swift -o "$work/check"
"$work/check" "$proof"
if [[ "${FRAME_REFERENCE:-0}" == 1 ]]; then
    python3 -B FrameDeliveryTests/perspective.py "$proof"
    FRAME_OPTIMIZATION="${FRAME_OPTIMIZATION:--Onone}" bash Tools/FrameRender/build.sh "$work/animuse-render"
    python3 FrameDeliveryTests/reference.py "$proof" "$work/animuse-render"
    python3 FrameDeliveryTests/profiles.py "$proof" "$work/animuse-render"
    python3 FrameDeliveryTests/replay.py "$proof" "$work/animuse-render"
fi
