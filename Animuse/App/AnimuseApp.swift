import SwiftUI
import AVFoundation

/// Window value: which document a window shows (nil = the last opened document).
struct DocWindow: Codable, Hashable {
    var id: String?
}

@main
struct AnimuseApp: App {
    var body: some Scene {
        WindowGroup("Animuse", for: DocWindow.self) { $window in
            WindowRoot(docID: window.wrappedValue?.id)
        }
    }
}

/// One AppModel per window so several documents can be open at once (iPad Stage Manager / Split View).
struct WindowRoot: View {
    @StateObject private var model: AppModel
    @State private var showOnboarding = UserDefaults.standard.bool(forKey: "onboarding.done") == false

    init(docID: String?) {
        _model = StateObject(wrappedValue: AppModel(openDocID: docID))
    }

    var body: some View {
        ContentView()
            .environmentObject(model)
            .preferredColorScheme(.dark)
            .onAppear {
                let session = AVAudioSession.sharedInstance()
                _ = try? session.setCategory(.playback, mode: .default)
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingSheet() { UserDefaults.standard.set(true, forKey: "onboarding.done") }
            }
    }
}
