#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-mimo-settings.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
enum MiMoTTS { static let voices = ["冰糖","苏打","Mia"] }
enum Keychain {
    static var calls: [(String, String, Bool)] = []
    static var succeeds = true
    static var stored: String?
    static func load(key: String) -> String? { stored }
    static func save(key: String, value: String, deviceOnly: Bool = false) -> Bool {
        calls.append((key, value, deviceOnly))
        if succeeds { stored = value.isEmpty ? nil : value }
        return succeeds
    }
}
final class UserDefaults {
    static let standard = UserDefaults()
    var saved: [String: String] = [:]
    func set(_ value: String, forKey key: String) { saved[key] = value }
    func string(forKey key: String) -> String? { saved[key] }
}
// Real type lives in Animuse/App/AppModel+FilmAgent.swift (not compiled here);
// the extracted saveMiMoSettings only clears the hold, so an empty stand-in
// keeps the real Animuse/App/AppModel.swift property type name.
struct FilmDubbingHold {}
final class AppModel {
    var filmDubbingHold: FilmDubbingHold?
SWIFT
awk '/static let miMoSettingsDidChange/ { on=1 } on && /@Published var isPlanning/ { exit } on { print }' \
    Animuse/App/AppModel.swift >> "$scratch/main.swift"
cat >> "$scratch/main.swift" <<'SWIFT'
}
let model = AppModel()
let secondWindow = AppModel()
let initialToken = secondWindow.miMoConfigurationVersion
precondition(secondWindow.miMoAPIKey.isEmpty && secondWindow.miMoVoice == "冰糖")
precondition(model.saveMiMoSettings(apiKey: "  dummy-token\n", voice: "冰糖"))
precondition(Keychain.calls.count == 1 && Keychain.calls[0].0 == "speech.mimo.apiKey")
precondition(Keychain.calls[0].1 == "dummy-token" && Keychain.calls[0].2)
precondition(model.miMoAPIKey == "dummy-token")
precondition(secondWindow.miMoAPIKey == "dummy-token")
precondition(secondWindow.miMoConfigurationVersion == model.miMoConfigurationVersion &&
             secondWindow.miMoConfigurationVersion != initialToken)
precondition(model.saveMiMoSettings(apiKey: "dummy-token", voice: "苏打"))
precondition(Keychain.calls.count == 1 && model.miMoVoice == "苏打")
precondition(UserDefaults.standard.saved == ["speech.mimo.voice":"苏打"])
precondition(!model.saveMiMoSettings(apiKey: "unsafe\nheader", voice: "苏打"))
precondition(!model.saveMiMoSettings(apiKey: "tp-fake-example", voice: "苏打"))
precondition(!model.saveMiMoSettings(apiKey: "  TP-fake-example  ", voice: "苏打"))
precondition(!model.saveMiMoSettings(apiKey: "ttp-fake-team-example", voice: "苏打"))
precondition(!model.saveMiMoSettings(apiKey: String(repeating: "x", count: 513), voice: "苏打"))
precondition(!model.saveMiMoSettings(apiKey: "dummy-token", voice: "unsupported"))
precondition(Keychain.calls.count == 1)
Keychain.succeeds = false
precondition(!model.saveMiMoSettings(apiKey: "replacement", voice: "Mia"))
precondition(!model.saveMiMoSettings(apiKey: "", voice: "Mia"))
precondition(model.miMoAPIKey == "dummy-token" && model.miMoVoice == "苏打")
precondition(UserDefaults.standard.saved == ["speech.mimo.voice":"苏打"])
Keychain.succeeds = true
precondition(model.saveMiMoSettings(apiKey: "", voice: "Mia"))
precondition(Keychain.calls.last?.1 == "" && model.miMoAPIKey.isEmpty && model.miMoVoice == "Mia")
precondition(secondWindow.miMoAPIKey.isEmpty && secondWindow.miMoVoice == "Mia")
precondition(UserDefaults.standard.saved == ["speech.mimo.voice":"Mia"])
print("PASS MiMo settings: device-only credential intent, replacement/removal, validation, failures, preference-only defaults")
SWIFT
"${SWIFTC:-swiftc}" -module-cache-path "$scratch/modules" "$scratch/main.swift" -o "$scratch/settings"
"$scratch/settings"
