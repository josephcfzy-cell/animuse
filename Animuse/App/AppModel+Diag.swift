import UIKit

private var launchLogged = false

extension AppModel {

    /// "wave（arm_left_fore） ×3 @0.0 · jump @1.6" for the log.
    static func describe(_ plan: PlanSpec) -> String {
        let items = plan.actions.map { a -> String in
            var text = a.preset
            let target = a.target.isEmpty ? a.hint : a.target
            if !target.isEmpty { text += "（\(target)）" }
            if a.repeatCount != 1 { text += " ×\(a.repeatCount)" }
            if a.start > 0 { text += String(format: " @%.1f", a.start) }
            return text
        }
        return items.isEmpty ? "（没有动作）" : items.joined(separator: " · ")
    }

    /// First appearance: earlier entries come back from disk, then this launch is noted.
    func logLaunchOnce() {
        guard !launchLogged else { return }
        launchLogged = true
        DiagLog.shared.loadFromDisk()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        var detail = "Animuse \(version) (\(build)) · iOS \(UIDevice.current.systemVersion) · \(Self.deviceModel) · 大脑=\(plannerKind.rawValue)"
        if let e = renderer?.setupError { detail += " · 渲染: \(e)" }
        DiagLog.note("启动", detail)
    }

    static var deviceModel: String {
        var info = utsname()
        uname(&info)
        let code = withUnsafePointer(to: &info.machine) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        let known: [String: String] = [
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max", "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone14,7": "iPhone 13", "iPhone14,8": "iPhone 13 mini", "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone12,1": "iPhone 11",
            "iPad16,3": "iPad Pro 13\" M4", "iPad16,6": "iPad Pro 11\" M4", "iPad14,1": "iPad Air M2",
        ]
        return known[code] ?? code
    }
}
