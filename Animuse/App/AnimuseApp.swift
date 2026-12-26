import SwiftUI
import UIKit
import AVFoundation
import Combine

/// Window value: which document a window shows (nil = the last opened document).
struct DocWindow: Codable, Hashable {
    var id: String?
}

@main
struct AnimuseApp: App {
    var body: some Scene {
        WindowGroup("Animuse", for: DocWindow.self) { $window in
            WindowRoot(docID: window?.id)
        }
    }
}

/// One AppModel per window so several documents can be open at once (iPad Stage Manager / Split View).
struct WindowRoot: View {
    @StateObject private var model: AppModel
    @AppStorage(PhoneLiveConfig.storageKey) private var liveConfig = Data()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.supportsMultipleWindows) private var supportsWindows

    init(docID: String?) {
        _model = StateObject(wrappedValue: AppModel(openDocID: docID))
    }

    var body: some View {
        ChatView()
            .environmentObject(model)
            .animuseAppearance()
            .animuseWindowAppearance()
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                // Do not immediately refill under memory pressure.
                _ = model.applyPreviewCache(.limit(0))
                model.filmAgent.reel?.timeline=nil
            }
            .onReceive(NotificationCenter.default.publisher(for: AppModel.miMoSettingsDidChange)) { _ in
                model.objectWillChange.send()
            }
            .onReceive(NotificationCenter.default.publisher(for: AppModel.deskDidChange)) { _ in
                model.loadDesk(restoreLayout:false)
            }
            .onReceive(NotificationCenter.default.publisher(for: DocumentLibrary.didSaveRevision)) { notice in
                guard scenePhase == .active, let receipt = ProjectStore.library.savedRevision(from:notice) else { return }
                model.receivedSavedReference(receipt)
            }
            .onChange(of: model.documentEpoch) { _, _ in
                updateDraftWindow(scenePhase)
                if scenePhase == .active { model.resumeSavedReferenceRefresh() }
            }
            .onChange(of: model.docID) { _, _ in
                updateDraftWindow(scenePhase)
                if scenePhase == .active { model.resumeSavedReferenceRefresh() }
            }
            .onAppear {
                updateDraftWindow(scenePhase)
                if scenePhase == .active { model.resumeSavedReferenceRefresh() }
                PhoneCrashReporter.shared.start()
                if let config = try? PhoneLiveConfig.decode(liveConfig) { config.apply(to: model) }
                let session = AVAudioSession.sharedInstance()
                // Opening another window must not interrupt an active recording.
                if !AudioCaptureSession.isActive, session.category != .playback, session.category != .record, session.category != .playAndRecord {
                    try? session.setCategory(.playback, mode: .default)
                }
            }
            .onChange(of: liveConfig) { _, data in
                if let config = try? PhoneLiveConfig.decode(data) { config.apply(to: model) }
            }
            .onDisappear {
                model.unregisterDraftReferenceWindow()
                model.suspendSavedReferenceRefresh()
                model.endMediaWatch()
                model.pause()
                model.renderer?.previewFrames.clear()
                model.flushDocumentIfNeeded()
            }
            .onOpenURL { url in
                guard url.isFileURL, ["animuse", "animuse-pack"].contains(url.pathExtension.lowercased()) else { return }
                model.openProject(from: url)
            }
            .onChange(of: scenePhase) { _, phase in
                updateDraftWindow(phase)
                if phase == .active { model.resumeSavedReferenceRefresh() }
                else { model.suspendSavedReferenceRefresh() }
                if phase == .background {
                    model.endMediaWatch()
                    model.pause()
                    model.renderer?.previewFrames.clear()
                    model.flushDocumentIfNeeded()
                }
            }
    }

    private func updateDraftWindow(_ phase:ScenePhase) {
        guard supportsWindows else { model.unregisterDraftReferenceWindow(); return }
        model.registerDraftReferenceWindow(visible:phase != .background,active:phase == .active)
    }

}
