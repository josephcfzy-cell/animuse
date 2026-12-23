#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "/tmp/animuse-comps.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
# Exercise the production transaction, history methods, export request,
# immutable worker inputs, Swift project IO, linked scene merge and Pose.
# The renderer *receiver* only records the request, not a video.
cat > "$scratch/Shell.swift" <<'SWIFT'
import Foundation
enum DiagLog {
    static func note(_ head: String, _ line: String) {}
    static func error(_ head: String, _ line: String) {}
}
SWIFT
awk '/^enum ExportFormat:/ {on=1} /^final class Exporter/ {exit} on {print}' Animuse/Export/Exporter.swift >> "$scratch/Shell.swift"
awk '/^enum Selection:/ {on=1} on {print} on && /^}/ {exit}' Animuse/App/AppModel.swift >> "$scratch/Shell.swift"
cat >> "$scratch/Shell.swift" <<'SWIFT'
final class Exporter {
    static var received: Project?
    static var settings: ExportOptions?
    struct Output { var url: URL; var frameCount: Int }
    func export(project: Project, options: ExportOptions,
                progress: @escaping @Sendable (Double) -> Void) async throws -> Output {
        Self.received = project; Self.settings = options
        return Output(url: URL(fileURLWithPath: "/tmp/receipt"), frameCount: 1)
    }
}
// startExport consults these only on the ProRes-audio and stale-finish paths,
// which the checks never request; stand-ins mirror Animuse signatures.
enum ProResSoundtrack {
    static func source(in project: Project) throws -> Int { 0 }
}
enum ProjectStore {
    static var exportsDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
    }
}
@MainActor final class AppModel {
    var project = Project()
    var documentName = ""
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
    func exportHTML(includeAudio: Bool, fps: Int, everySourceFrame: Bool = false) {}
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} /^    private func restoreHistoryProject/ {end=1} end && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/Shell.swift"
awk '/^    func startExport\(/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel+IO.swift >> "$scratch/Shell.swift"
echo '}' >> "$scratch/Shell.swift"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/App/{AppModel+LayerComps,AppModel+IO}.swift Animuse/UI/{LayersPanel,LayerCompsSheet,ExportPanel}.swift \
    Animuse/Core/{LayerComps,Project,LinkedScenes}.swift Animuse/Export/{Exporter,LayerCompArchive}.swift UITests/LayerCompUITests.swift
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$scratch/modules" -j 3 \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,LinkedScenes,LayerComps,PortableMedia}.swift \
    Animuse/App/AppModel+LayerComps.swift Animuse/IO/DocumentLibrary.swift Animuse/Export/{PSDLayerVisibility,LayerCompArchive}.swift \
    "$scratch/Shell.swift" LayerCompTests/Checks.swift -o "$scratch/check"
"$scratch/check" "$@"
