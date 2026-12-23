#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-clocks.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sw="${SWIFTC:-swiftc}"
# Host uses the actual frame-rate command, step and history implementations.
# UI and disk side effects are replaced, not the actual mutation/sampling code.
cat > "$work/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var paused = false
    var toast = ""
    var revisions = 0
    func pause() { paused = true }
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func changed() { revisions += 1 }
    func scrub(to time: Double) { currentTime = max(0,min(project.duration,time)) }
SWIFT
awk '/^    func (mutate\(label:|stepFrames\()/ {on=1} on { print } on && /^    }/ {on=0}' Animuse/App/AppModel.swift >> "$work/main.swift"
echo '}' >> "$work/main.swift"
cat FrameClockTests/Checks.swift >> "$work/main.swift"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{ProductionTimelineSheet,TimelinePanel,ExportPanel,FilmMasterSheet}.swift \
    Animuse/Export/{Exporter,SequenceArchive,EXRImage,NativeBatchRenderer,NativeBatchReel,NativeFilmMaster}.swift \
    NativeTests/FrameClockAcceptanceTests.swift
flags=()
if [[ "$(uname -s)" == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,AutoRigger,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,TimelineRipple,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,JointPatch,LocalRigTools,SmartShapeEdit,PaintStyleEdit,MohoPreflight,PathFollowEdit,PortableMedia,VectorOutlineEdit}.swift \
    Animuse/App/AppModel+Timeline.swift Animuse/Export/{BatchRenderQueue,BatchCheckpoint,FilmMasterMedia}.swift \
    Animuse/Core/MohoSwitchData.swift Animuse/IO/Moho*.swift "$work/main.swift" -o "$work/test"
"$work/test" "$work"
if [[ -n "${CLOCK_REEL:-}" ]]; then
    PYTHONDONTWRITEBYTECODE=1 python3 FrameClockTests/verify.py "$CLOCK_REEL" "${CLOCK_OUTPUT:-$work/render}"
fi
