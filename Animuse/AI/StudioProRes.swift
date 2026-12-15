import Foundation

/// The job names a format and an audio choice, never a file or destination.
enum StudioProRes {
    static let shape = "prores_movie"

    static func action(sound: Bool) -> ActionSpec {
        var a = ActionSpec()
        a.preset = "studio_tool"; a.shape = shape; a.hint = sound ? "sound" : "silent"
        return a
    }

    static func soundChoice(_ a: ActionSpec) -> Bool? {
        if a == action(sound:true) { return true }
        if a == action(sound:false) { return false }
        return nil
    }

    static func localPlan(_ input: String) -> PlanSpec? {
        let trimmed = input.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
            .lowercased().filter{ !$0.isWhitespace }
        let addSound = ["导出有声prores","导出有声prores4444","导出prores带音频","导出prores4444带音频","导出prores有声",
                        "导出有声透明mov","导出透明mov带音频","exportproreswithaudio"]
        let mute = ["导出prores","导出prores4444","导出无声prores","导出静音prores","导出无声prores4444",
                    "导出prores静音","导出透明mov","导出无声透明mov","exportprores","exportproressilent"]
        if addSound.contains(trimmed) || mute.contains(trimmed) {
            var p = PlanSpec()
            p.actions = [action(sound:addSound.contains(trimmed))]
            return p
        }
        if (trimmed.contains("prores") || trimmed.contains("透明mov")) &&
            (trimmed.contains("导出") || trimmed.contains("export")) {
            var p = PlanSpec()
            p.reply = "还未导出。请单独发送「导出有声 ProRes」或「导出无声 ProRes」，核对后确认。"
            return p
        }
        return nil
    }
}
