#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-media.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sw="${SWIFTC:-swiftc}"
for dep in ffmpeg ffprobe python3; do command -v "$dep" >/dev/null || { echo "Need $dep" >&2; exit 1; }; done
python3 PortableMediaTests/fixtures.py "$work"
mkdir -p "$work/devB" "$work/devC" "$work/out"
cat > "$work/Controller.swift" <<'SWIFT'
import Foundation
@MainActor final class AppModel {
    var project = Project(), documentEpoch = UUID(), documentName = ""
    var revision = 0, currentTime = 0.0, history = History()
    var selection = Optional<UUID>.none, selectedKeys = Set<TimelineKey>()
    var watchedMedium: PortableMedia.Target?, mediaWatchTask: Task<Void, Never>?
    var watchedMediaTargets: Set<PortableMedia.Target> = []
    var pendingStudioHandoff: Int?, pendingStudioReview: Int?, drag: Int?, strokePoints: [Vec2] = []
    var isRecording = false, speechTask: Int?, filmInstallationInProgress = false
    var isPlaying = false, isPlanning = false, chatBusy = false
    var audioRequestID = UUID(), waveform: Int?, exportTask: Int?
    struct Queue { var isRunning = false }
    var renderQueue = Queue()
    var toast = "", refreshes = 0
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func changed() { revision += 1 }
    func attachAudioPlayer() { refreshes += 1 }
    func startAudioPlayback() { isPlaying = true }
    func pause() { isPlaying = false }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} /^    private func restoreHistoryProject/ {end=1} end && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/Controller.swift"
echo '}' >> "$work/Controller.swift"
"$sw" -frontend -parse -target arm64-apple-ios17.0 \
 Animuse/{Core/{Project,PortableMedia},IO/{PortableMediaFiles,PortableMediaApple},App/{AppModel,AnimuseApp,AppModel+Editing,AppModel+Documents,AppModel+Tier5,AppModel+IO,AppModel+Tools,AppModel+PortableMedia,PortableMediaWatch},Audio/AudioMixFiles,UI/{DocumentSheet,LayersPanel,PortableMediaSheet,StudioMediaApproval},App/AppModel+StudioMedia,AI/StudioMedia}.swift NativeTests/PortableMediaAcceptanceTests.swift
cp Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger}.swift "$work/"
cp Animuse/App/{AppModel+PortableMedia,PortableMediaWatch}.swift Animuse/IO/PortableMediaFiles.swift "$work/"
cp PortableMediaTests/Checks.swift "$work/"
"$sw" -parse-as-library -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" "$work"/*.swift -o "$work/verify"
"$work/verify" "$work"
python3 PortableMediaTests/verify.py "$work"
if [[ -n "${MEDIA_PROOF:-}" ]]; then
  mkdir -p "$MEDIA_PROOF"
  cp -r "$work/out/." "$MEDIA_PROOF/"
fi
