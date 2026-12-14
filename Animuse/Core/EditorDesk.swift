import Foundation

/// Device preferences, never project content. The wire protocol can propose a
/// binding, but it cannot dispatch a keystroke, run a macro, or edit a document.
enum EditorDesk {
    enum Problem: LocalizedError {
        case collision(Command), invalidChord, badLayout, badName, duplicate, missing, full, stale, corrupt, unchanged
        var errorDescription: String? {
            switch self {
            case .collision(let other): return "已分配给「\(other.title)」，请先取消原绑定或交换按键。"
            case .invalidChord: return "请选择 ⌘ 搭配字母或数字。系统保留的组合不可用。"
            case .badLayout: return "布局参数无效，请检查工具、标签顺序与面板尺寸。"
            case .badName: return "预设名称限 1–32 个字，可用文字、数字、空格、短横线与下划线。"
            case .duplicate: return "工作区已存在。请换个名字，或在本机预设页更新。"
            case .missing: return "没有这个工作区或可撤回的设置。请先检查工作区。"
            case .full: return "最多保存 16 套自定义工作区。"
            case .stale: return "工作区已改变，请重新打开后核对。"
            case .corrupt: return "本机工作区版本不支持或数据受损。未覆盖原设置。"
            case .unchanged: return "设置没有变化。"
            }
        }
    }

    enum Command: String, CaseIterable, Codable, Identifiable {
        case undo, redo, copy, copyArt, paste, duplicate, flip, save, fit
        case play, first, back, forward, prevKey, nextKey, prevColor, nextColor, mark
        case onion, skeleton, hidePanel, hideTools, settings
        case rotate, ik, move, draw, points, weight, scatter, pan
        case ai, layers, bones, props, timeline, export
        var id: String { rawValue }
        var title: String {
            switch self {
            case .undo: return "撤销"
            case .redo: return "重做"
            case .copy: return "复制"
            case .copyArt: return "只复制图层"
            case .paste: return "粘贴"
            case .duplicate: return "创建副本"
            case .flip: return "水平翻转图层"
            case .save: return "保存工程"
            case .fit: return "适合画布"
            case .play: return "播放或暂停"
            case .first: return "回到起点"
            case .back: return "上一帧"
            case .forward: return "下一帧"
            case .prevKey: return "上一关键帧"
            case .nextKey: return "下一关键帧"
            case .prevColor: return "上一色标键"
            case .nextColor: return "下一色标键"
            case .mark: return "添加标记"
            case .onion: return "切换洋葱皮"
            case .skeleton: return "切换骨骼显示"
            case .hidePanel: return "切换面板"
            case .hideTools: return "切换工具栏"
            case .settings: return "工作区设置"
            case .rotate: return "旋转"
            case .ik: return "IK"
            case .move: return "移动"
            case .draw: return "画笔"
            case .points: return "点编辑"
            case .weight: return "权重"
            case .scatter: return "散布"
            case .pan: return "平移"
            case .ai: return "AI 面板"
            case .layers: return "图层面板"
            case .bones: return "骨骼面板"
            case .props: return "属性面板"
            case .timeline: return "时间轴面板"
            case .export: return "导出面板"
            }
        }
    }

    static let panels: [Command] = [.ai,.layers,.bones,.props,.timeline,.export]
    static let tools: [Command] = [.rotate,.ik,.move,.draw,.points,.weight,.scatter,.pan]

    /// Only exact, normalized bindings are stored. No unmodified keys or
    /// command-space, tabs, return, system window, launcher, or screenshot keys.
    struct Chord: Codable, Hashable {
        static let keys = Array("abcdefghijklmnopqrstuvwxyz0123456789").map(String.init)
        var key: String
        var shift = false
        var option = false
        var control = false
        init(_ key: String, shift: Bool = false, option: Bool = false, control: Bool = false) {
            self.key = key; self.shift = shift; self.option = option; self.control = control
        }
        init?(wire: String) {
            guard wire.utf8.count < 48 else { return nil }
            let tokens = wire.components(separatedBy:"+")
            guard let last = tokens.last else { return nil }
            self.init(last, shift:tokens.contains("shift"), option:tokens.contains("opt"), control:tokens.contains("ctrl"))
            guard self.wire == wire, valid else { return nil }
        }
        var wire: String {
            "cmd+" + (control ? "ctrl+" : "") + (option ? "opt+" : "") + (shift ? "shift+" : "") + key
        }
        var title: String {
            (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + "⌘" + key.uppercased()
        }
        var valid: Bool {
            guard Self.keys.contains(key) else { return false }
            if ["h","q","w","m","n","a","x"].contains(key), !control && !option && !shift { return false }
            if shift && ["3","4","5"].contains(key) { return false }
            if control && option { return false } // VoiceOver modifiers
            return true
        }
    }

    enum Dock: String, Codable, CaseIterable {
        case auto, left, right, bottom
        var title: String {
            switch self {
            case .auto: return "自适应"
            case .left: return "左侧"
            case .right: return "右侧"
            case .bottom: return "底部"
            }
        }
    }

    enum ColorJump: String, Codable, CaseIterable {
        case any, red, orange, green, blue, violet, cadetBlue, coral, pink, tan, turquoise, yellow
        var title: String {
            switch self {
            case .any: return "任意色标"
            case .red: return "红"
            case .orange: return "橙"
            case .green: return "绿"
            case .blue: return "蓝"
            case .violet: return "紫"
            case .cadetBlue: return "军蓝"
            case .coral: return "珊瑚"
            case .pink: return "粉"
            case .tan: return "棕褐"
            case .turquoise: return "青绿"
            case .yellow: return "黄"
            }
        }
    }

    struct Layout: Codable, Equatable {
        var dock: Dock = .auto
        var panel: Command = .ai
        var tool: Command = .rotate
        var tabs = EditorDesk.panels
        var strip = EditorDesk.tools
        var width = 350
        var height = 300
        var showPanel = true
        var showTools = true
        var bones = true
        var onion = false
        var colorJump: ColorJump = .any

        func validate() throws {
            guard tabs.count == panels.count, Set(tabs) == Set(panels), tabs.contains(panel),
                  strip.count == tools.count, Set(strip) == Set(tools), strip.contains(tool),
                  (316...570).contains(width), (168...600).contains(height) else { throw Problem.badLayout }
        }
        /// Compact windows and the time ruler need the full width. A temporary
        /// split view never overwrites the stored dock or preferred dimensions.
        func resolved(width w: Double, height h: Double) -> Dock {
            guard panel != .timeline, w.isFinite, h.isFinite, w >= 560, h >= 180 else { return .bottom }
            if dock == .auto { return w > h * 1.18 ? .right : .bottom }
            return dock
        }
        var summary: String {
            let places = "\(dock.title) · 侧宽 \(width) / 底高 \(height) 点"
            let visibility = (showPanel ? panel.title : "面板隐藏") + " · " + (showTools ? tool.title : "工具栏隐藏")
            let overlays = (bones ? "骨骼开" : "骨骼关") + " · " + (onion ? "洋葱皮开" : "洋葱皮关")
            return places + "\n" + visibility + "\n" + overlays + " · 跳转：" + colorJump.title
        }
    }

    struct Profile: Codable, Equatable {
        var layout = Layout()
        var shortcuts = defaults
        static let defaults: [String:Chord] = [
            "undo":Chord("z"), "redo":Chord("z",shift:true), "copy":Chord("c"), "paste":Chord("v"),
            "duplicate":Chord("d"), "save":Chord("s"), "fit":Chord("0"), "play":Chord("p"),
            "back":Chord("j"), "forward":Chord("l"), "first":Chord("k"),
            "prevKey":Chord("j",shift:true), "nextKey":Chord("l",shift:true),
            "prevColor":Chord("j",option:true), "nextColor":Chord("l",option:true),
            "settings":Chord("k",shift:true), "hidePanel":Chord("i",shift:true),
            "hideTools":Chord("u",shift:true), "onion":Chord("o",shift:true),
            "ai":Chord("1"), "layers":Chord("2"), "bones":Chord("3"), "props":Chord("4"),
            "timeline":Chord("5"), "export":Chord("6")
        ]
        func validate() throws {
            try layout.validate()
            var used = Set<Chord>()
            for (id, chord) in shortcuts {
                guard let command = Command(rawValue:id), chord.valid else { throw Problem.invalidChord }
                guard used.insert(chord).inserted else { throw Problem.collision(command) }
            }
        }
        func owner(of chord: Chord) -> Command? {
            guard chord.valid, let id = shortcuts.first(where: { $0.value == chord })?.key else { return nil }
            return Command(rawValue:id)
        }
        mutating func set(_ command: Command, to chord: Chord?, swap: Bool = false) throws {
            if let chord {
                guard chord.valid else { throw Problem.invalidChord }
                if let other = owner(of:chord), other != command {
                    guard swap else { throw Problem.collision(other) }
                    shortcuts[other.rawValue] = shortcuts[command.rawValue]
                }
            }
            shortcuts[command.rawValue] = chord
        }
        func resolve(_ chord: Chord, typing: Bool, blocked: Bool) -> Command? {
            guard !typing && !blocked else { return nil }
            return owner(of:chord)
        }
    }

    struct Preset: Codable, Equatable, Identifiable {
        var name: String
        var profile: Profile
        var id: String { EditorDesk.fold(name) }
    }

    static func fold(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.folding(options:[.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
    }
    static func validName(_ s: String) -> Bool {
        (1...32).contains(s.count) && s.utf8.count <= 128 &&
        s == s.trimmingCharacters(in:.whitespacesAndNewlines) &&
        s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.union(CharacterSet(charactersIn:" _-")).contains($0) }
    }

    static let factory: [Preset] = [
        Preset(name:"原画",profile:Profile(layout:Layout(dock:.left,panel:.layers,tool:.draw,bones:false,onion:true))),
        Preset(name:"绑定",profile:Profile(layout:Layout(dock:.right,panel:.bones,tool:.ik,width:376))),
        Preset(name:"剪辑",profile:Profile(layout:Layout(dock:.bottom,panel:.timeline,tool:.pan,height:360,showTools:false,bones:false))),
        Preset(name:"审片",profile:Profile(layout:Layout(panel:.export,tool:.pan,showPanel:false,showTools:false,bones:false)))
    ]

    struct Snapshot: Codable, Equatable {
        var active = Profile()
        var presets: [Preset] = []
        func validate() throws {
            try active.validate()
            guard presets.count <= 16 else { throw Problem.full }
            var seen = Set(factory.map(\.id))
            for item in presets {
                guard validName(item.name) else { throw Problem.badName }
                guard seen.insert(item.id).inserted else { throw Problem.duplicate }
                try item.profile.validate()
            }
        }
        mutating func save(_ name: String, update: Bool = false) throws {
            guard validName(name) else { throw Problem.badName }
            let key = fold(name)
            guard !factory.contains(where: { $0.id == key }) else { throw Problem.duplicate }
            if let i = presets.firstIndex(where: { $0.id == key }) {
                guard update else { throw Problem.duplicate }
                presets[i].profile = active
            } else {
                guard !update else { throw Problem.missing }
                guard presets.count < 16 else { throw Problem.full }
                presets.append(Preset(name:name,profile:active))
            }
        }
        mutating func recall(_ name: String) throws {
            guard let item = (factory + presets).first(where: { $0.id == fold(name) }) else { throw Problem.missing }
            active = item.profile
        }
        mutating func remove(_ name: String) throws {
            guard let i = presets.firstIndex(where: { $0.id == fold(name) }) else { throw Problem.missing }
            presets.remove(at:i)
        }
    }

    struct Book: Codable, Equatable {
        var version = 1
        var generation = 0
        var current = Snapshot()
        var previous: Snapshot?
        var future: Snapshot?
        func validate() throws {
            guard version == 1, (0..<Int.max).contains(generation) else { throw Problem.corrupt }
            try current.validate(); try previous?.validate(); try future?.validate()
        }
        func capturing(_ live: Layout) -> Snapshot {
            var snap = current; snap.active.layout = live; return snap
        }
    }

    enum Change {
        case bind(Command, Chord?), recall(String), save(String), remove(String)
        case layout(Dock,Command,Command,Int,Int), color(ColorJump), flag(String,Bool)
        case order([Command],Bool), undo, redo, reset
        case draft(Snapshot)
    }

    struct Proposal: Equatable {
        let base: Book
        let live: Layout
        let after: Book
        let title: String
        var explanation: String {
            let p = after.current.active
            var lines = [title,p.layout.summary]
            let old = base.current.active
            for c in Command.allCases where p.shortcuts[c.rawValue] != old.shortcuts[c.rawValue] {
                lines.append(c.title + "：" + (old.shortcuts[c.rawValue]?.title ?? "无") + " → " + (p.shortcuts[c.rawValue]?.title ?? "无"))
            }
            if p.layout.tabs != live.tabs { lines.append("面板顺序：" + p.layout.tabs.map(\.title).joined(separator:"、")) }
            if p.layout.strip != live.strip { lines.append("工具顺序：" + p.layout.strip.map(\.title).joined(separator:"、")) }
            lines.append("更改本机工作区与新窗口默认设置。不修改工程、不执行快捷键。")
            return lines.joined(separator:"\n")
        }
    }

    static func prepare(_ change: Change, in book: Book, live: Layout) throws -> Proposal {
        try book.validate(); try live.validate()
        let old = book.capturing(live)
        var next = old, result = book
        let title: String
        switch change {
        case .bind(let command, let chord):
            try next.active.set(command,to:chord)
            title = "快捷键 · " + command.title
        case .recall(let name): try next.recall(name); title = "切换到「\(name)」并采用其快捷键"
        case .save(let name): try next.save(name); title = "保存工作区「\(name)」"
        case .remove(let name): try next.remove(name); title = "删除工作区「\(name)」"
        case .layout(let dock,let panel,let tool,let w,let h):
            next.active.layout.dock = dock; next.active.layout.panel = panel; next.active.layout.tool = tool
            next.active.layout.width = w; next.active.layout.height = h
            next.active.layout.showPanel = true; next.active.layout.showTools = true
            title = "调整面板与工具"
        case .color(let value): next.active.layout.colorJump = value; title = "色标跳转 · " + value.title
        case .order(let items,let isTabs):
            if isTabs { next.active.layout.tabs = items } else { next.active.layout.strip = items }
            title = isTabs ? "调整面板顺序" : "调整工具顺序"
        case .flag(let name,let state):
            switch name {
            case "panel": next.active.layout.showPanel = state
            case "tools": next.active.layout.showTools = state
            case "bones": next.active.layout.bones = state
            case "onion": next.active.layout.onion = state
            default: throw Problem.badLayout
            }
            title = "更改显示选项"
        case .undo:
            guard let prior = book.previous else { throw Problem.missing }
            next = prior; title = "撤回工作区设置"
        case .redo:
            guard let subsequent = book.future else { throw Problem.missing }
            next = subsequent; title = "恢复工作区设置"
        case .reset: next.active = Profile(); title = "恢复默认布局和按键，保留命名预设"
        case .draft(let value): next = value; title = "保存工作区编辑"
        }
        guard next != old || next != book.current else { throw Problem.unchanged }
        if case .undo = change { result.previous = nil; result.future = old }
        else { result.previous = old; result.future = nil }
        result.generation += 1
        result.current = next
        try result.validate()
        return Proposal(base:book,live:live,after:result,title:title)
    }

    static func inspect(_ book: Book, live: Layout) -> String {
        let lines = Command.allCases.map { command in
            command.title + " (" + command.rawValue + ") · " + (book.current.active.shortcuts[command.rawValue]?.title ?? "无")
        }
        var header = ["工作区 v\(book.generation)", live.summary]
        let names = (factory + book.current.presets).map(\.name)
        header.append("内置与已存：" + names.joined(separator:"、"))
        header.append("面板顺序：" + live.tabs.map(\.title).joined(separator:"、"))
        header.append("工具顺序：" + live.strip.map(\.title).joined(separator:"、"))
        header.append("示例：设置快捷键 下一关键帧 cmd+shift+r")
        return (header + lines).joined(separator:"\n")
    }

    /// Every write is a single, validated envelope. Compare both the currently
    /// displayed window state and the shared disk snapshot before committing.
    @MainActor struct Store {
        static let key = "animuse.editorDesk.v1"
        let defaults: UserDefaults
        init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
        func load() throws -> Book {
            guard let raw = defaults.object(forKey:Self.key) else { return Book() }
            guard let data = raw as? Data, data.count < 1_048_576,
                  let book = try? JSONDecoder().decode(Book.self,from:data) else { throw Problem.corrupt }
            try book.validate()
            return book
        }
        func commit(_ proposal: Proposal, live: Layout) throws -> Book {
            guard proposal.live == live, try load() == proposal.base else { throw Problem.stale }
            try proposal.after.validate()
            let bytes = try JSONEncoder().encode(proposal.after)
            guard bytes.count < 1_048_576 else { throw Problem.full }
            defaults.set(bytes,forKey:Self.key)
            let verified = try load()
            guard verified == proposal.after else { throw Problem.corrupt }
            return verified
        }
    }
}
