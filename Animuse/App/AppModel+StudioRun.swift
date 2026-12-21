import Foundation
#if canImport(Combine)
import Combine
#endif

/// Only locally bound requests can enter this review, never a general planner action.
/// No path, URL, opaque shelf ID, linked instance ID or approval is accepted.
/// The shelf is resolved on-device, after which all displayed IDs are frozen.
enum StudioRun {
    static let usage = "请单独发送「批量导出 片头、片尾 有声 逐段：1原尺寸、2半尺寸静音」「开始渲染队列」「重试未完成渲染」「重新渲染第2段」「引用工程《布景》」「刷新第1个引用」或「刷新全部引用」。需要你核对来源后确认。"

    enum Batch: Equatable {
        case named([String]), pending, retry, replay, redo(Int)
    }
    enum Request: Equatable {
        case batch(Batch, Options)
        case attach(String)
        case attachRoot(String, String)
        case relink(Int, String)
        case unlink(Int)
        case refresh(Int?) // one-based; nil = all, including listed dependencies
        case invalid
    }
    enum ItemEdit: String, Sendable {
        case half, full, mute, halfMuted, fullMuted, reset

        /// Unmentioned fields on a retained row keep their local overrides.
        /// In particular a size-only edit must not lift an existing mute.
        func applying(to base: BatchItemOptions) -> BatchItemOptions {
            var result = base
            switch self {
            case .half: result.halfSize = true
            case .full: result.halfSize = false
            case .mute: result.muted = true
            case .halfMuted: result = .init(halfSize:true, muted:true)
            case .fullMuted: result = .init(halfSize:false, muted:true)
            case .reset: result = .init()
            }
            return result
        }
    }
    struct Options: Equatable {
        var audio: Bool?
        var half: Bool?
        var seconds: Int?
        var reel = false
        var itemEdits = [Int:ItemEdit]() // one-based *queue* positions; never project identifiers

        var rowTokens: [String] {
            itemEdits.sorted { $0.key < $1.key }.map { "ROW_\($0.key)=\($0.value.rawValue)" }
        }

        func applying(to base: BatchRenderSettings) -> BatchRenderSettings {
            .init(includeAudio: audio ?? base.includeAudio, halfSize: half ?? base.halfSize,
                  segmentSeconds: seconds ?? base.segmentSeconds)
        }
    }

    /// Local and isolated cloud dispatch use this same closed suffix. Never
    /// interpret words inside a quoted project title as an export setting.
    static func takeItemEdits(_ text: inout String, into options: inout Options) -> Bool {
        guard text.contains("逐段") else { return true }
        var quoted = false
        for i in text.indices {
            if text[i] == "《" { quoted = true; continue }
            if text[i] == "》" { quoted = false; continue }
            guard !quoted, text[i...].hasPrefix("逐段：") || text[i...].hasPrefix("逐段:") else { continue }
            guard i > text.startIndex, text[text.index(before:i)].isWhitespace,
                  let suffix = StudioPhrases.match(#"逐段[：:]\s*(.+)"#,String(text[i...])) else { return false }
            let items = suffix[1].components(separatedBy:CharacterSet(charactersIn:"、,，"))
            guard (1...32).contains(items.count) else { return false }
            for token in items {
                guard let m = StudioPhrases.match(#"\s*([1-9][0-9]?)\s*(半尺寸静音|原尺寸静音|半尺寸|原尺寸|静音|跟随队列)\s*"#,token),
                      let index = Int(m[1]), index <= 32,
                      options.itemEdits[index] == nil else { return false }
                switch m[2] {
                case "半尺寸": options.itemEdits[index] = .half
                case "原尺寸": options.itemEdits[index] = .full
                case "静音": options.itemEdits[index] = .mute
                case "原尺寸静音": options.itemEdits[index] = .fullMuted
                case "半尺寸静音": options.itemEdits[index] = .halfMuted
                case "跟随队列": options.itemEdits[index] = .reset
                default: return false
                }
            }
            text = String(text[..<i]).trimmingCharacters(in:.whitespaces)
            return !text.isEmpty
        }
        return true
    }

    static func name(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("《"), s.hasSuffix("》") { s = String(s.dropFirst().dropLast()) }
        guard !s.isEmpty, s.utf8.count <= 200, s == s.trimmingCharacters(in:.whitespaces),
              s != ".", s != "..", !s.contains(".."),
              s.rangeOfCharacter(from:CharacterSet(charactersIn:"/\\:：；;《》\n\r").union(.controlCharacters)) == nil,
              s.range(of:#"(?i)(?:不要|不必|取消|拒绝|删除|清空|分享|上传|然后|接着|并导出|\.animuse|\.mp4|\.mov|https?://)"#,options:.regularExpression) == nil
        else { return nil }
        return s
    }

    /// A conversational shortcut for explicit multi-document requests only.
    /// Preserve both successful and malformed legacy local commands. Titles
    /// are never a reason to call a provider, even if a title contains a verb.
    /// The returned string is local input for the closed-vocabulary scanner;
    /// it is never a provider message.
    static func dispatchInput(_ text:String) -> String? {
        if text.hasPrefix("智能调度") { return text }
        guard text.contains("《") || StudioDispatch.claims(text) else { return nil }
        let body = StudioBridge.automatic(text) ?? text
        let outside = body.replacingOccurrences(of:#"《[^《》]*》"#,with:"《》",options:.regularExpression)
        if StudioDispatch.claims(outside) { return text } // malformed / nested prefix: refuse locally
        let slots = outside.filter { $0 == "《" }.count
        guard slots > 0 else { return nil }
        let reference = ["引用","重新关联"].contains(where:outside.contains) ||
            (outside.contains("引入") && outside.contains("图层"))
        let batch = slots >= 2 && ["接在","拼成","合片","拼接","合并","连成","串成","合成","导出","渲染"].contains(where:outside.contains)
        guard (reference || batch), request(body) == nil else { return nil }
        return "智能调度：" + body
    }

    static func request(_ text: String) -> Request? {
        var s = text.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
        let lower = s.lowercased().filter { !$0.isWhitespace }
        guard ["批量导出","批量渲染","批处理导出","渲染队列","重试未完成渲染","重新渲染第","整批重新渲染",
               "刷新全部引用","更新全部引用","刷新所有引用","刷新引用","刷新工程引用","更新工程引用","更新引用",
               "更新所有引用","跨工程引用","工程引用","引用工程","刷新第","更新第","重新关联第","解除第",
               "batchrender","refreshreferences"].contains(where:lower.contains)
        else { return nil }
        guard s.utf8.count <= 2048, s.rangeOfCharacter(from:.controlCharacters) == nil,
              !["不要","不必","取消","禁止","无需","别再","不想","；",";","然后","接着","分享","上传","删除","清空"].contains(where:s.contains)
        else { return .invalid }
        for prefix in ["请帮我","帮我","请"] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces); break
        }
        if StudioPhrases.match(#"(?:逐级)?(?:刷新|更新)(?:全部|所有)?(?:跨工程|工程)?引用(?:图层|组)?|refresh references"#,s) != nil {
            return .refresh(nil)
        }
        if let m = StudioPhrases.match(#"(?:逐级)?(?:刷新|更新)(?:跨工程|工程)?引用(?:图层|组)?\s*第?\s*([1-9][0-9]?)\s*(?:组|个)?"#,s)
            ?? StudioPhrases.match(#"(?:逐级)?(?:刷新|更新)第\s*([1-9][0-9]?)\s*(?:组|个)?(?:跨工程|工程)?引用(?:图层|组)?"#,s),
           let index = Int(m[1]), index <= 32 { return .refresh(index) }
        if let m = StudioPhrases.match(#"(?:引用工程|添加跨工程引用)\s*《([^《》]+)》"#,s), let n = name(m[1]) {
            return .attach(n)
        }
        if let m = StudioPhrases.match(#"(?:引用工程|添加跨工程引用)\s*《([^《》]+)》\s*的?\s*(?:顶层图层|图层|顶层组|组)\s*《([^《》]+)》"#,s),
           let n = name(m[1]), let scope = name(m[2]) { return .attachRoot(n,scope) }
        if let m = StudioPhrases.match(#"重新关联第\s*([1-9][0-9]?)\s*(?:组|个)?(?:跨工程|工程)?引用\s*(?:到|至|为)(?:工程)?《([^《》]+)》"#,s),
           let index = Int(m[1]), index <= 32, let n = name(m[2]) { return .relink(index,n) }
        if let m = StudioPhrases.match(#"解除第\s*([1-9][0-9]?)\s*(?:组|个)?(?:跨工程|工程)?引用"#,s),
           let index = Int(m[1]), index <= 32 { return .unlink(index) }
        // Leave unrelated ordinal edits to their original parser.
        if ["刷新第","更新第","重新关联第","解除第"].contains(where:lower.contains) && !lower.contains("引用") { return nil }
        var options = Options()
        guard takeItemEdits(&s,into:&options) else { return .invalid }
        // Both natural, bracketed syntax and compact, whitespace-delimited
        // suffixes bind the same typed options. No ignored trailing text.
        if let natural = StudioPhrases.match(#"(?:把|将)(《[^《》]+》)(?:和|、)(《[^《》]+》)批量(?:导出|渲染)(?:成|为)?(有声|静音)?(合片|视频|MP4)?"#,s) {
            s = "批量导出 " + natural[1] + "、" + natural[2]
            if !natural[3].isEmpty { s += " " + natural[3] }
            if natural[4] == "合片" { s += " 合片" }
        }
        var tokens = s.split(whereSeparator:\.isWhitespace)
        var format = false
        optionsLoop: while tokens.count > 1, let last = tokens.last {
            switch last.lowercased() {
            case "合片","并合片","reel":
                guard !options.reel else { return .invalid }
                options.reel = true
            case "静音","有声","silent","sound":
                guard options.audio == nil else { return .invalid }
                options.audio = ["有声","sound"].contains(last.lowercased())
            case "半尺寸","原尺寸","half","full":
                guard options.half == nil else { return .invalid }
                options.half = ["半尺寸","half"].contains(last.lowercased())
            case "mp4","视频":
                guard !format else { return .invalid }
                format = true
            case "不分段":
                guard options.seconds == nil else { return .invalid }
                options.seconds = 0
            default:
                guard let span = StudioPhrases.match(#"分段([1-9][0-9]{0,2})秒"#,String(last)) else { break optionsLoop }
                guard options.seconds == nil, let n = Int(span[1]), n <= 600 else { return .invalid }
                options.seconds = n
            }
            tokens.removeLast()
        }
        // Do not turn two different local names into the same one by
        // collapsing whitespace while removing trailing options.
        guard let last = tokens.last else { return .invalid }
        let body = String(s[..<last.endIndex])
        let batch: Batch
        switch body.lowercased() {
        case "开始渲染队列","启动渲染队列","继续渲染队列","批量导出","批量渲染","批量导出视频","批量导出mp4","batch render":
            batch = .pending
        case "重试未完成渲染","重试渲染队列","重试未完成的渲染队列": batch = .retry
        case "整批重新渲染","重新执行渲染队列": batch = .replay
        default:
            if let m = StudioPhrases.match(#"(?:重排渲染队列|重新渲染)第\s*([1-9][0-9]?)\s*段"#,body),
               let i = Int(m[1]), i <= 32 {
                batch = .redo(i)
            } else if let m = StudioPhrases.match(#"(?:批量导出|批量渲染|批处理导出|batch render)\s*[:：]?\s+(.+)"#,body) {
                let parts = m[1].components(separatedBy:CharacterSet(charactersIn:"、,，"))
                let names = parts.compactMap(name)
                guard (2...32).contains(names.count), names.count == parts.count,
                      options.itemEdits.keys.allSatisfy({ $0 <= names.count }),
                      names.count + (options.reel ? 1 : 0) <= 32 else { return .invalid }
                batch = .named(names)
            } else { return .invalid }
        }
        return .batch(batch,options)
    }

    enum Problem: LocalizedError {
        case busy, stale, missing, blocked, noQueue, empty, noHost, duplicate, notReady, incompatible, wrongItem
        var errorDescription:String? {
            switch self {
            case .busy: return "请先完成当前编辑、录音或导出。"
            case .stale: return "工程、来源或渲染队列已经变化。请重新发送请求。"
            case .missing: return "找不到指定的本机已保存工程或引用。请检查名称，或先「检查引用组」。"
            case .duplicate: return "本机有重名工程，请先改为不同名称，或在「打开渲染队列」中手动选择。"
            case .blocked: return "已有未完成任务。请先「开始渲染队列」或「重试未完成渲染」，不会自动清空。"
            case .noQueue: return "还没有待渲染工程。请按顺序提供本机已保存的工程名，例如「批量导出 片头、片尾 合片 有声」。"
            case .empty: return "没有符合条件的待渲染项。重做已完成的片段可用「重新渲染第2段」或「整批重新渲染」。"
            case .noHost: return "请先保存当前工程，再使用工程引用。"
            case .notReady: return "请先完成其他待渲染片段；单段重做只会重新渲染该段和它的合片。"
            case .incompatible: return "合片需要至少两段，包含合片最多 32 项。局部重做请保留原尺寸和声音设置，或整批重新渲染。"
            case .wrongItem: return "逐段设置只能指向本轮要渲染的工程段，不含合片或复用段。请按队列序号指定，如「逐段：1原尺寸、2半尺寸静音」。"
            }
        }
    }

    struct BatchPlan {
        let mode: Batch
        let settings: BatchRenderSettings
        let rows: [BatchJob]
        let appendReel: Bool
        let indices: [Int]
        let named: [DocumentLibrary.DocSummary]
        let labels: [String]
        let itemOptions: [Int:BatchItemOptions] // zero-based active document rows

        var heading: String {
            switch mode {
            case .named: return "批量导出"
            case .pending: return "开始队列"
            case .retry: return "重试未完成项"
            case .replay: return "整批重新渲染"
            case .redo(let n): return "重新渲染第 \(n) 段"
            }
        }

        var details: String {
            let sound = settings.includeAudio ? "保留已有音轨" : "静音"
            let size = settings.halfSize ? "半尺寸" : "原尺寸"
            let slices = settings.segmentSeconds.map { $0 == 0 ? "不分段" : "每 \($0) 秒缓存" } ?? "按工程设置缓存"
            let clear = !named.isEmpty && !rows.isEmpty ? "当前列表的完成记录将移出，先前的文件保留。\n" : ""
            return "队列默认：\(sound) · \(size) · \(slices)。逐段设置以清单为准。\n" + clear +
                "各段开始时读取本机最新保存版本，按原帧率导出 MP4，不保存当前编辑、不覆盖成片、不自动分享。合片要求同尺寸和帧率，请保持前台。"
        }

        init(_ mode: Batch, options: Options, jobs: [BatchJob], base: BatchRenderSettings,
             shelf: [DocumentLibrary.DocSummary]) throws {
            self.mode = mode
            rows = jobs
            appendReel = options.reel
            var active = [Int]()
            var names = [DocumentLibrary.DocSummary]()
            switch mode {
            case .named(let titles):
                guard jobs.allSatisfy({ if case .completed = $0.state { return true }; return false }) else { throw Problem.blocked }
                guard titles.count >= 2, titles.count + (options.reel ? 1 : 0) <= BatchRenderQueue.maximumJobs else { throw Problem.incompatible }
                for title in titles { names.append(try StudioRun.find(title, in:shelf)) }
                active = Array(names.indices)
            case .pending:
                guard !jobs.isEmpty else { throw Problem.noQueue }
                active = jobs.indices.filter { jobs[$0].state == .pending }
            case .retry: active = jobs.indices.filter { jobs[$0].canRetry || jobs[$0].state == .pending }
            case .replay: active = Array(jobs.indices)
            case .redo(let index):
                guard jobs.indices.contains(index-1), !jobs[index-1].isReel, case .completed = jobs[index-1].state else { throw Problem.empty }
                guard !jobs.contains(where: { $0.state == .pending }) else { throw Problem.notReady }
                active = jobs.indices.filter { $0 == index-1 || jobs[$0].isReel }
            }
            let settings = options.applying(to:names.isEmpty ? base : BatchRenderSettings())
            let previousReel = names.isEmpty && jobs.contains(where:\.isReel)
            if options.reel {
                let n = names.isEmpty ? jobs.count : names.count
                guard !previousReel, n >= 2, n < BatchRenderQueue.maximumJobs else { throw Problem.incompatible }
                active.append(n)
            }
            guard !active.isEmpty else { throw Problem.empty }
            // Only the to-be-rendered document rows can be changed. Never
            // silently target a finished/reused clip or the dependent reel.
            var resolved = [Int:BatchItemOptions]()
            for i in active {
                if !names.isEmpty {
                    guard names.indices.contains(i) else { continue }
                    resolved[i] = BatchItemOptions()
                } else if jobs.indices.contains(i), !jobs[i].isReel {
                    resolved[i] = jobs[i].itemOptions
                }
            }
            for (number, edit) in options.itemEdits {
                guard number > 0, let original = resolved[number - 1] else { throw Problem.wrongItem }
                resolved[number - 1] = edit.applying(to: original)
            }
            self.itemOptions = resolved
            if names.isEmpty && (options.reel || previousReel) && jobs.indices.contains(where:{ !jobs[$0].isReel && !active.contains($0) }) {
                guard settings.halfSize == base.halfSize, settings.includeAudio == base.includeAudio else { throw Problem.incompatible }
                for i in jobs.indices where !jobs[i].isReel && !active.contains(i) {
                    guard case .completed(let movie) = jobs[i].state else { throw Problem.notReady }
                    // Joining a previous clip can otherwise smuggle its sound
                    // into a "silent" reel, e.g. after a manual queue change.
                    guard settings.includeAudio || !movie.spec.hasAudio else { throw Problem.incompatible }
                }
            }
            self.settings = settings
            self.indices = active
            self.named = names
            let joining = options.reel || active.contains { jobs.indices.contains($0) && jobs[$0].isReel }
            let listed = names.isEmpty && joining ? (Array(jobs.indices) + (options.reel ? [jobs.count] : [])) : active
            self.labels = try listed.map { i in
                let suffix = resolved[i].map { " · " + $0.summary(settings) } ?? ""
                if !names.isEmpty, i < names.count { return "\(i+1). " + names[i].name + suffix }
                if !names.isEmpty || i >= jobs.count || jobs[i].isReel { return "\(i+1). 合片（前面全部片段）" }
                guard case .document(let id) = jobs[i].source, StudioRun.safeID(id) else { throw Problem.missing }
                if !active.contains(i) {
                    guard case .completed(let movie) = jobs[i].state else { throw Problem.notReady }
                    let spec = movie.spec
                    return "\(i+1). \(id) · 复用已完成视频，不读工程 · \(spec.width)×\(spec.height) · \(spec.hasAudio ? "有声" : "静音")"
                }
                guard let doc = shelf.first(where:{ $0.id == id }) else { throw Problem.missing }
                return "\(i+1). " + doc.name + " · " + id + suffix
            }
        }

        var documents: [String] {
            if !named.isEmpty { return named.map(\.id) }
            return indices.compactMap { i in
                guard rows.indices.contains(i), case .document(let id) = rows[i].source else { return nil }
                return id
            }
        }

        @MainActor func install(in queue:BatchRenderQueue) throws {
            guard !queue.isRunning, !queue.isRestoring, queue.jobs == rows else { throw Problem.stale }
            switch mode {
            case .named:
                guard named.allSatisfy({ BatchCheckpoint.validID($0.id) }) else { throw Problem.missing }
                if !rows.isEmpty { queue.clear() }
                for doc in named { guard queue.addDocument(id:doc.id,title:doc.name) else { throw Problem.stale } }
            case .retry: queue.retryUnfinished()
            case .redo(let index): queue.redoDocument(rows[index-1].id)
            case .replay: queue.prepareAgain()
            case .pending: break
            }
            for (i, options) in itemOptions {
                guard queue.jobs.indices.contains(i), queue.setItemOptions(options,for:queue.jobs[i].id)
                else { throw Problem.stale }
            }
            if appendReel, !queue.appendReel(title:"合片") { throw Problem.incompatible }
            guard queue.canStart, queue.jobs.indices.filter({ queue.jobs[$0].state == .pending }) == indices else { throw Problem.stale }
        }
    }

    private static func safeID(_ id:String) -> Bool {
        BatchCheckpoint.validID(id) && id.rangeOfCharacter(from:.controlCharacters) == nil &&
        id.rangeOfCharacter(from:CharacterSet(charactersIn:"\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}")) == nil
    }

    static func find(_ name:String, in shelf:[DocumentLibrary.DocSummary]) throws -> DocumentLibrary.DocSummary {
        let matches = shelf.filter { $0.name == name }
        guard matches.count <= 1 else { throw Problem.duplicate }
        guard let doc = matches.first, safeID(doc.id) else { throw Problem.missing }
        return doc
    }
}

extension StudioRun {
    struct Review {
        let title: String
        var details: String
        let entries: [String]
        let sources: [DocumentLibrary.Handle] // metadata only, never a path from the prompt
        let batch: BatchPlan?
        let reference: ReferenceShelf.Request?
        let rootTitle: String? // resolved only in the approved local document

        static func make(_ request: Request, library: DocumentLibrary, snapshot: Project, host: String?,
                         jobs: [BatchJob], settings: BatchRenderSettings) throws -> Review {
            let shelf: [DocumentLibrary.DocSummary]
            if case .unlink = request { shelf = [] } else { shelf = library.list() }
            if case .batch(let mode, let options) = request {
                let plan = try BatchPlan(mode,options:options,jobs:jobs,base:settings,shelf:shelf)
                let sources = try library.reviewedSources(Set(plan.documents))
                return Review(title:plan.heading,details:plan.details,entries:plan.labels,sources:sources,
                              batch:plan,reference:nil,rootTitle:nil)
            }
            guard let host else { throw Problem.noHost }
            var ids = Set<String>(), entries = [String]()
            let selection: ReferenceShelf.Request
            let title: String
            var rootTitle: String?
            var details = "确认后只读取列出的本机来源，不改源工程、不开启自动同步。保留本地覆盖；有冲突则整组停止。成功后可一次撤销。"
            func include(_ id:String, _ prefix:String) throws {
                // Display the *local* shelf identifier, not just an untrusted
                // sourceName attached to a downloaded or shared project.
                guard id != host else { throw LinkedScenes.Problem.selfLink }
                guard let doc = shelf.first(where:{ $0.id == id }), StudioRun.safeID(id)
                else { throw Problem.missing }
                ids.insert(id)
                entries.append(prefix + doc.id)
                guard ids.count <= 128, entries.count <= 256 else { throw LinkedScenes.Problem.limits }
            }
            switch request {
            case .attach(let name), .attachRoot(let name,_):
                let item = try StudioRun.find(name,in:shelf)
                if case .attachRoot(_,let root) = request {
                    guard StudioRun.safeID(root) else { throw Problem.missing }
                    rootTitle = root
                    try include(item.id,"顶层「\(root)」· ")
                } else { try include(item.id,"完整画面 · ") }
                selection = .attach(item.id,nil)
                title = "添加工程引用"
            case .relink(let index,let name):
                guard snapshot.linkedSceneList.indices.contains(index-1) else { throw Problem.missing }
                let current = snapshot.linkedSceneList[index-1]
                let item = try StudioRun.find(name,in:shelf)
                guard current.sourceID != item.id else { throw Problem.stale }
                try include(item.id,"第 \(index) 个引用，改为读取 · ")
                selection = .relink(current.id,item.id)
                title = "重新关联第 \(index) 个引用"
                details = "只读取下列新来源，不读取旧文件。新工程须保留原图层标识。若不匹配或本地修改有冲突，保留原画面。成功后可一次撤销。"
            case .unlink(let index):
                guard snapshot.linkedSceneList.indices.contains(index-1) else { throw Problem.missing }
                let current = snapshot.linkedSceneList[index-1]
                let label = snapshot.layer(current.groupID)?.name ?? current.sourceName
                entries.append("第 \(index) 个引用 · " + StudioDiscovery.label(label))
                selection = .unlink(current.id)
                title = "解除第 \(index) 个引用"
                details = "保留画面并转换为本机可编辑图层，停止跟随原来源。不读取或改写来源文件。可一步撤销。"
            case .refresh(let one):
                let links = snapshot.linkedSceneList
                guard !links.isEmpty, links.count <= 32 else { throw Problem.missing }
                var chosen = [LinkedScene]()
                for (index,link) in links.enumerated() where one == nil || one == index+1 {
                    try link.validateDependencies(excluding:host)
                    try include(link.sourceID,"第 \(index+1) 个引用 · ")
                    for edge in link.dependencyList {
                        try include(edge.sourceID,"　依赖第 \(edge.depth) 级 · ")
                    }
                    chosen.append(link)
                }
                guard !chosen.isEmpty else { throw Problem.missing }
                selection = .refreshDependencies(chosen)
                title = "刷新 \(chosen.count) 个工程引用"
            default: throw Problem.missing
            }
            let sources = try library.reviewedSources(ids)
            return Review(title:title,details:details,entries:entries,sources:sources,
                          batch:nil,reference:selection,rootTitle:rootTitle)
        }
    }

    @MainActor
    final class Approval {
        enum State: Equatable {
            case ready, checking, rendering, finished(String, Bool)
        }
        let review: Review
        let queue: BatchRenderQueue
        let library: DocumentLibrary
        let host: String?
        let snapshot: Project
        let originalSettings: BatchRenderSettings
        #if canImport(Combine)
        @Published
        #endif
        var state = State.ready
        var didStartQueue = false

        init(_ review:Review, queue:BatchRenderQueue, library:DocumentLibrary, host:String?, snapshot:Project) {
            self.review = review
            self.queue = queue
            self.library = library
            self.host = host
            self.snapshot = snapshot
            self.originalSettings = queue.settings
        }

        func cancel() {
            switch state {
            case .rendering: queue.cancelAll()
            case .finished: return
            default: break
            }
            state = .finished("已取消，保留已完成的文件。",false)
        }
    }
}

#if canImport(Combine)
extension StudioRun.Approval: ObservableObject {}
#endif

extension AppModel {
    private var studioRunBusy: Bool {
        isRecording || inputActive || baking || renderQueue.isRunning || exportTask != nil ||
            speechTask != nil || fileDeskSession.active != nil || pendingStudioReview != nil ||
            filmInstallationInProgress
    }

    /// Resolve an isolated provider tool request, not a general planner action.
    /// Never discover models, send project context, retry, or switch providers.
    func proposeDispatchedRun(_ dispatch:StudioDispatch, inChat:Bool, settingsMatch:() -> Bool) async throws -> String {
        guard plannerKind == .cloud, !studioRunBusy, pendingStudioHandoff == nil else { throw StudioRun.Problem.busy }
        #if ANIMUSE_CONTROLLER_HOST
        guard let queue = studioRunTestQueue else { throw StudioRun.Problem.busy }
        let transport:AnyClass? = studioDispatchTestTransport
        #else
        let queue = renderQueue
        let transport:AnyClass? = nil
        #endif
        guard !queue.isRestoring, !queue.isRunning else { throw StudioRun.Problem.busy }
        let manual = cloudModel.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let model = manual.isEmpty ? CloudWire.pickModel(detectedModels) : manual else {
            return StudioDispatch.unavailable
        }
        let epoch = documentEpoch, version = revision, host = docID, snapshot = project
        let jobs = queue.jobs, settings = queue.settings
        func current() -> Bool {
            !Task.isCancelled && epoch == documentEpoch && version == revision && docID == host &&
            settingsMatch() && (!manual.isEmpty || CloudWire.pickModel(detectedModels) == model) &&
            !studioRunBusy && pendingStudioHandoff == nil && !queue.isRestoring && !queue.isRunning &&
            queue.jobs == jobs && queue.settings == settings && snapshot == project
        }
        guard current() else { throw StudioRun.Problem.stale }
        if inChat { assistantNote("正在请云端模型安排任务。工程和图层名已替换为编号，稍后请核对。") }
        let request = try await dispatch.propose(provider:cloudProvider,baseURL:cloudBaseURL,key:cloudAPIKey,
                                                 model:model,generation:cloudGeneration(for:model),protocolClass:transport)
        guard current() else { throw StudioRun.Problem.stale }
        return await proposeStudioRun(request,inChat:inChat,preview:false,viaTool:true,stillCurrent:current)
    }

    /// Prepare a list of local document metadata only. All callers share the
    /// same review and explicit on-device consent before opening any source.
    func proposeStudioRun(_ request:StudioRun.Request, inChat:Bool, preview:Bool,
                          viaTool:Bool = false, stillCurrent:() -> Bool = { true }) async -> String {
        guard request != .invalid, !preview else { return StudioRun.usage }
        guard !studioRunBusy, pendingStudioHandoff == nil else { return StudioRun.Problem.busy.localizedDescription }
        #if ANIMUSE_CONTROLLER_HOST
        guard let queue = studioRunTestQueue, let library = studioRunTestLibrary else { return StudioRun.usage }
        #else
        let queue = renderQueue, library = ProjectStore.library
        #endif
        guard !queue.isRestoring, !queue.isRunning else { return StudioRun.Problem.busy.localizedDescription }
        let epoch = documentEpoch, version = revision, snapshot = project, host = docID
        let jobs = queue.jobs, settings = queue.settings
        do {
            var review = try await Task.detached(priority:.userInitiated) {
                try StudioRun.Review.make(request,library:library,snapshot:snapshot,host:host,jobs:jobs,settings:settings)
            }.value
            guard !Task.isCancelled, !studioRunBusy, documentEpoch == epoch, revision == version, docID == host,
                  queue.jobs == jobs, !queue.isRunning, !queue.isRestoring, queue.settings == settings,
                  pendingStudioHandoff == nil, snapshot == project, stillCurrent() else { throw StudioRun.Problem.stale }
            if viaTool { review.details = "云端工具提案 · 来源名称由本机匹配。\n" + review.details }
            let approval = StudioRun.Approval(review,queue:queue,library:library,host:host,snapshot:snapshot)
            let handoff = StudioHandoff(kind:.studioRun(approval),epoch:epoch,revision:version,inChat:inChat,wasPlaying:isPlaying)
            pause()
            pendingStudioHandoff = handoff
            return "已准备「" + review.title + "」。请核对来源，确认前不读取工程内容或启动任务。"
        } catch { return error.localizedDescription }
    }

    /// Exactly one on-device approval. Handoff identity is checked again after
    /// every suspension; a stale/cancelled response cannot mutate a new project.
    func approveStudioRun(_ handoff: StudioHandoff) async {
        guard case .studioRun(let approval) = handoff.kind,
              pendingStudioHandoff?.id == handoff.id, approval.state == .ready else { return }
        let review = approval.review, queue = approval.queue, library = approval.library
        let original = approval.snapshot, host = approval.host
        func current() -> Bool {
            pendingStudioHandoff?.id == handoff.id &&
            handoff.matches(epoch:documentEpoch,revision:revision) && docID == host &&
            original == project && !Task.isCancelled && !studioRunBusy && !chatBusy && !isPlanning &&
            !queue.isRunning && !queue.isRestoring && queue.settings == approval.originalSettings
        }
        func finish(_ text:String, failed:Bool) {
            approval.state = .finished(text,failed)
            guard documentEpoch == handoff.epoch, pendingStudioHandoff?.id == handoff.id else { return }
            if handoff.inChat { assistantNote(text) } else { showToast(text,error:failed) }
        }
        approval.state = .checking
        do {
            guard current() else { throw StudioRun.Problem.stale }
            let task = Task.detached(priority:.userInitiated) { () throws -> ReferenceShelf.Result? in
                try Task.checkCancellation()
                try library.checkReadSet(review.sources)
                if let request = review.reference, let host {
                    let selected: ReferenceShelf.Request
                    if case .attach(let id,_) = request, let title = review.rootTitle {
                        let source = try ReferenceShelf.preview(sourceID:id,hostID:host,in:library)
                        let roots = source.roots.filter { $0.title == title }
                        guard roots.count == 1, let root = roots.first else { throw LinkedScenes.Problem.sourceLayer }
                        try Task.checkCancellation()
                        try library.checkReadSet(review.sources)
                        selected = .attach(id,root.id)
                    } else { selected = request }
                    let result = try ReferenceShelf.perform(selected,host:original,hostID:host,library:library)
                    try Task.checkCancellation()
                    try library.checkReadSet(review.sources)
                    try ProjectFile.validate(result.project)
                    return result
                }
                return nil
            }
            let refreshed = try await withTaskCancellationHandler(operation:{ try await task.value }, onCancel:{ task.cancel() })
            guard current(), approval.state == .checking else { throw StudioRun.Problem.stale }
            if let result = refreshed {
                if result.changed {
                    mutate(label:review.title,coalesce:0) { $0 = result.project }
                    selectedKeys.removeAll()
                    if let focus = result.focus { selection = .layer(focus) }
                    else if let id = selection.layerID, project.layer(id) == nil { selection = .none }
                    else if let id = selection.boneID, project.bone(id) == nil { selection = .none }
                }
                finish(result.changed ? "已" + review.title + "，可一步撤销。" : "引用与本机来源一致，没有改动。",failed:false)
                pendingStudioHandoff = nil
                return
            }
            guard let batch = review.batch else { throw StudioRun.Problem.stale }
            try batch.install(in:queue)
            approval.didStartQueue = true
            approval.state = .rendering
            let epoch = handoff.epoch, handoffID = handoff.id, inChat = handoff.inChat
            queue.start(settings:batch.settings) { [weak self, weak approval, weak queue] in
                guard let approval, let queue, approval.state == .rendering else { return }
                let outcomes = batch.indices.compactMap { i in queue.jobs.indices.contains(i) ? queue.jobs[i].state : nil }
                var completed = 0, failed = 0, cancelled = 0
                for status in outcomes {
                    switch status {
                    case .completed: completed += 1
                    case .cancelled: cancelled += 1
                    default: failed += 1
                    }
                }
                var text = "本轮渲染完成 \(completed)/\(batch.indices.count) 项，失败 \(failed) 项，取消 \(cancelled) 项。"
                if let first = outcomes.first, case .failed(let reason) = first, reason.hasPrefix("合片预检：") {
                    text += "\n" + reason
                }
                approval.state = .finished(text,completed != batch.indices.count)
                guard let self, self.documentEpoch == epoch, self.pendingStudioHandoff?.id == handoffID else { return }
                if inChat { self.assistantNote(text) } else { self.showToast(text,error:completed != batch.indices.count) }
            }
        } catch {
            guard approval.state == .checking else { return }
            finish(error is CancellationError ? "已取消。" : error.localizedDescription,failed:true)
        }
    }
}
