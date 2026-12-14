import Foundation

extension AppModel {
    /// A single non-UI boundary. Production never accepts a caller-supplied
    /// endpoint or transport. Standalone film tests can substitute this method.
    nonisolated static func renderMiMoSpeech(text: String, apiKey: String, voice: String,
                                            sampleRate: Double) async throws -> [Float] {
        try await MiMoTTS.synthesize(text: text, apiKey: apiKey, voice: voice, sampleRate: sampleRate)
    }
}
