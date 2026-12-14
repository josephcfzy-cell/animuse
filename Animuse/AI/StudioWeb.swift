import Foundation

/// A request is built only from an explicit local phrase. It contains no
/// output path, publish destination, filename, or external media input.
enum StudioWeb {
    static func action(sound: Bool) -> ActionSpec {
        var item = ActionSpec()
        item.preset = "studio_tool"; item.shape = "web_exact"; item.hint = sound ? "sound" : "silent"
        return item
    }

    static func soundChoice(_ item: ActionSpec) -> Bool? {
        if item == action(sound:true) { return true }
        if item == action(sound:false) { return false }
        return nil
    }

    static func localPlan(_ prompt: String) -> PlanSpec? {
        let trimmed = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
            .lowercased().filter { !$0.isWhitespace }
        let withSound = ["逐帧导出网页","逐帧导出有声网页","导出逐帧网页动画","导出有声逐帧网页",
                         "exportexacthtml","exportexacthtmlwithaudio"]
        let silent = ["逐帧导出无声网页","导出无声逐帧网页","exportexactsilenthtml"]
        if withSound.contains(trimmed) || silent.contains(trimmed) {
            var result = PlanSpec()
            result.actions = [action(sound:withSound.contains(trimmed))]
            return result
        }
        if (trimmed.contains("逐帧") && trimmed.contains("网页")) || trimmed.contains("exacthtml") {
            var result = PlanSpec()
            result.reply = "没有开始导出。请单独发送「逐帧导出有声网页」或「逐帧导出无声网页」，核对后再确认。"
            return result
        }
        return nil
    }
}
