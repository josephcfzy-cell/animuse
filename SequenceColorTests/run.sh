#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-sequence.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
proof="${SEQUENCE_PROOF:-$scratch/proof}"
mkdir -p "$proof"
if [[ "${SEQUENCE_REFERENCE:-0}" = "1" ]]; then
  python3 SequenceColorTests/reference.py generate "$proof"
fi
# Use the production AppModel controller and sequence branch of Exporter.
# Only native GPU readback, observation, unrelated output codecs and the
# export directory are replaced; no synthetic pixel is an iOS render claim.
cat > "$scratch/Receiver.swift" <<'SWIFT'
import Foundation
enum BatchRenderProblem: Error { case invalidSource }
enum DiagLog {
    static func note(_ h: String, _ s: String) {}
    static func error(_ h: String, _ s: String) {}
}
enum ProjectStore { static let exportsDirectory = URL(fileURLWithPath: CommandLine.arguments[1]) }
#if os(Linux)
func autoreleasepool<T>(_ work: () throws -> T) rethrows -> T { try work() }
#endif
final class Renderer {
    static func make() -> Renderer? { Renderer() }
    func readPSDPlate(project: Project, time: Double, width: Int, height: Int, layer: UUID?) -> [UInt8]? { fatalError("Not a color sequence") }
    var saved: Project?
    func prepare(project: Project, streamingShotAssets: Bool) {
        precondition(streamingShotAssets)
        saved = project
    }
    func renderBGRA(project: Project, time: Double, width: Int, height: Int) -> [UInt8]? {
        precondition(project == saved)
        precondition(project.transparentBackground && project.backgroundGradient == nil)
        let n = width * height * 4
        var bytes = [UInt8](repeating: 0, count: n)
        let value = UInt8((time * Double(project.fps)).rounded())
        for i in stride(from: 0, to: n, by: 4) {
            bytes[i] = value
            bytes[i+2] = project.layers[0].visible ? 255 : 0
            bytes[i+3] = 255
        }
        return bytes
    }
}
SWIFT
awk '/^public struct ActionSpec:/ {on=1} /^\/\/\/ The legacy decoder/ {exit} on {print}' Animuse/AI/Planner.swift >> "$scratch/Receiver.swift"
awk '/^enum ExportFormat:/ {on=1} /^    \/\/\/ Layered PSD of/ {exit} on {print}' Animuse/Export/Exporter.swift >> "$scratch/Receiver.swift"
cat >> "$scratch/Receiver.swift" <<'SWIFT'
    func exportAnimated(project: Project, options: ExportOptions,
        progress: @escaping @Sendable (Double) -> Void) throws -> Output { fatalError() }
    func exportPSD(project: Project, depth: Int, time: Double,
        progress: @escaping @Sendable (Double) -> Void) throws -> Output { fatalError() }
SWIFT
awk '/^    func export\(project:/ {on=1} /^        if proRes \{/ {exit} on {print}' Animuse/Export/Exporter.swift >> "$scratch/Receiver.swift"
cat >> "$scratch/Receiver.swift" <<'SWIFT'
        _ = clock; _ = proRes
        fatalError("Unexpected format")
    }
}
SWIFT
awk '/^enum Selection:/ {on=1} on {print} on && /^}/ {exit}' Animuse/App/AppModel.swift >> "$scratch/Receiver.swift"
cat >> "$scratch/Receiver.swift" <<'SWIFT'
@MainActor final class AppModel {
    var project = Project()
    var documentName = ""
    var documentEpoch = UUID()
    var selection = Selection.none
    var revision = 0
    var currentTime = 0.0
    var history = History()
    var selectedKeys = Set<TimelineKey>()
    var audioRequestID = UUID()
    var isPlaying = false
    var exportProgress: Double?
    var exportResult: URL?
    var exportMessage: String?
    var exportEpoch = UUID()
    var exportTask: Task<Void, Never>?
    var toast = ""
    struct Queue { var isRunning = false }
    var renderQueue = Queue()
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func changed() { revision += 1 }
    func endMediaWatch() {}
    func attachAudioPlayer() {}
    func startAudioPlayback() {}
    func exportHTML(includeAudio: Bool = true, fps: Int? = nil, everySourceFrame: Bool = false) { fatalError() }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} /^    private func restoreHistoryProject/ {end=1} end && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/Receiver.swift"
awk '/^    func startExport\(/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel+IO.swift >> "$scratch/Receiver.swift"
echo '}' >> "$scratch/Receiver.swift"
# StudioSequence uses the same anchored full-string match as the chat parser.
sed -n '/^enum StudioPhrases {/,/^    }/p' Animuse/AI/StudioPhrases.swift >> "$scratch/Receiver.swift"
echo '}' >> "$scratch/Receiver.swift"
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{ExportPanel,SequenceColorSettings,StudioHandoffSheet,LayerCompsSheet,LayersPanel}.swift \
    Animuse/Export/{EXRImage,EXRScanline,EXRPiz,EXRReader,EXRPlate,SequenceColor,SequencePNG,SequenceArchive,Exporter,LayerCompArchive}.swift \
    Animuse/App/{AppModel+EXR,AppModel+StudioHandoff,AppModel+IO}.swift
flags=()
if [[ "$(uname -s)" = Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
"$sw" -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-3}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,LinkedScenes,LayerComps}.swift \
    Animuse/Export/{EXRImage,EXRScanline,EXRPiz,EXRReader,EXRPlate,SequenceColor,SequencePNG,SequenceArchive,LayerCompArchive,ProResSoundtrack}.swift \
    Animuse/Core/PSDWriter.swift Animuse/Export/{PSDSequence,PSDLayerVisibility}.swift \
    Animuse/App/AppModel+EXR.swift "$scratch/Receiver.swift" Animuse/AI/StudioSequence.swift SequenceColorTests/{Checks,CodecGrid,FloatPlate,SequenceGrammar}.swift -o "$scratch/check"
"$scratch/check" "$proof"
if [[ "${SEQUENCE_REFERENCE:-0}" = "1" ]]; then
  python3 SequenceColorTests/reference.py validate "$proof"
fi
