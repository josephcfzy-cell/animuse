import Foundation

/// A file verb is an intention, never a file handle. Source URLs, destinations,
/// accounts and share recipients do not exist in the model-side vocabulary.
enum StudioFileDesk {
    static let id = "file_desk"

    enum Mode: String, CaseIterable {
        case clone, window, pack, cloud, restore, save, share, cancel, celShelf
        var title: String {
            switch self {
            case .celShelf: return "跨工程画稿库"
            case .clone: return "复制当前工程"
            case .window: return "在新窗口打开工程副本"
            case .pack: return "打包当前工程"
            case .cloud: return "备份工程到 iCloud"
            case .restore: return "恢复工程包副本"
            case .save: return "保存导出副本"
            case .share: return "分享导出结果"
            case .cancel: return "取消当前导出"
            }
        }
    }

    struct Request: Equatable {
        let mode: Mode
        let name: String
        let shelf: CelExposure.Transfer?
        init(_ mode: Mode, name: String = "", shelf: CelExposure.Transfer? = nil) {
            self.mode = mode; self.name = name; self.shelf = shelf
        }
        var action: ActionSpec {
            var a = ActionSpec()
            a.preset = StudioFileDesk.id; a.shape = mode.rawValue; a.target = name
            if let shelf {
                a.hint = shelf.content.rawValue
                a.value = Double(shelf.source); a.from = Double(shelf.slot); a.to = Double(shelf.destination)
                a.x = Double(shelf.start); a.y = Double(shelf.count)
                a.side = shelf.insert ? "insert" : "replace"; a.switchTo = shelf.reuse ? "reuse" : "copy"
            }
            return a
        }
    }

    static let instructions = """
    - file_desk: only one explicit, reviewed request on the CURRENT editor; shape clone (new independent local document) | window (new independent copy and request iPad window) | pack (local .animuse-pack including referenced audio) | cloud (explicit iCloud package backup) | restore (user chooses package; new local project) | celShelf (user manually picks a local pack to preview and import editable cel drawings into CURRENT project, never restore a project; optional exact zero-based fields only on explicit directions: hint drawing/strip/library, value source track, from drawing/strip first frame, to target track or -1 new, x first target frame, y frame count 1..4000, side insert/replace, switchTo reuse/copy; library requires from=x=0,y=1,side=replace) | save (local copy of latest export) | share (prepare latest result for user-controlled share sheet, no recipient) | cancel (current single export only). Never suggest a URL, path, recipient, script, automatic sharing or selecting another project. Leave target empty unless the person uses the literal local clone/window naming command. clearFirst=false; never mix with other actions; never claim completion.
    """

    static func decode(_ a: ActionSpec) -> Request? {
        guard a.preset == id, let mode = Mode(rawValue:a.shape) else { return nil }
        if !a.target.isEmpty {
            guard mode == .clone || mode == .window, validName(a.target) else { return nil }
        }
        var shelf: CelExposure.Transfer?
        if mode == .celShelf, !a.hint.isEmpty {
            guard let kind = CelExposure.Transfer.Content(rawValue:a.hint),
                  let source = Int(exactly:a.value), let slot = Int(exactly:a.from),
                  let dest = Int(exactly:a.to), let start = Int(exactly:a.x),
                  let count = Int(exactly:a.y) else { return nil }
            let choice = CelExposure.Transfer(source:source,destination:dest,content:kind,slot:slot,
                start:start,count:count,insert:a.side == "insert",reuse:a.switchTo == "reuse")
            guard choice.valid else { return nil }
            shelf = choice
        }
        let request = Request(mode,name:a.target,shelf:shelf)
        return request.action == a ? request : nil
    }
    static func valid(_ a: ActionSpec) -> Bool { decode(a) != nil }

    private static func validName(_ text: String) -> Bool {
        guard text.utf8.count <= 96, !text.isEmpty,
              text == text.trimmingCharacters(in:.whitespacesAndNewlines),
              text.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || " _-".unicodeScalars.contains($0) }),
              !["并","然后","接着","随后","再导出","再删除","再上传","icloud","http"," and "," then "].contains(where:text.lowercased().contains)
        else { return false }
        return true
    }

    private static let aliases: [Mode:[String]] = [
        .celShelf:["跨工程画稿库","打开跨工程画稿库","从工程包导入画稿","导入跨工程画稿","跨项目画稿库","导入跨项目画稿","importcellibrary"],
        .clone:["复制当前工程","复制当前项目","创建工程副本","保存工程副本","克隆当前工程","duplicatecurrentproject","clonecurrentproject"],
        .window:["在新窗口打开工程副本","在新窗口打开当前工程副本","新窗口打开副本","新窗口打开工程副本","opencopyinnewwindow"],
        .pack:["打包当前工程","打包工程","导出工程包","打包工程和音频","打包当前工程和音频","exportprojectpackage","packcurrentproject"],
        .cloud:["备份工程到icloud","备份当前工程到icloud","把当前工程备份到icloud","备份工程包到icloud","backupcurrentprojecttoicloud"],
        .restore:["恢复工程包副本","从工程包恢复副本","从icloud恢复工程包","恢复icloud工程包","restoreprojectpackage"],
        .save:["保存导出副本","保存导出结果副本","保存最近导出副本","另存导出结果","savelastexportcopy"],
        .share:["分享导出结果","分享最近导出","分享最近导出结果","sharelastexport"],
        .cancel:["取消当前导出","取消导出","停止当前导出","cancelcurrentexport","cancelexport"]
    ]
    private static func compact(_ s:String) -> String {
        s.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。!！")))
            .lowercased().filter { !$0.isWhitespace }
    }
    static func mentions(_ prompt:String) -> Bool {
        let s = compact(prompt)
        return aliases.values.contains { $0.contains(where:s.contains) } ||
            ["跨工程画稿","跨项目画稿","工程副本","项目副本","工程包","新窗口","icloud","导出副本","导出结果","file_desk","animuse-pack","projectpackage"].contains(where:s.contains)
    }

    static func refusal() -> PlanSpec {
        var p = PlanSpec()
        p.reply = "请单独说明操作，例如「复制当前工程」「打包当前工程」「在新窗口打开工程副本」「备份工程到 iCloud」「恢复工程包副本」「跨工程画稿库」「保存导出副本」「分享导出结果」或「取消当前导出」。请勿提供路径或收件人。"
        return p
    }

    /// Literal commands are intercepted before any planner, including the
    /// configured cloud provider. Reject negation, extra operations and URLs.
    static func localPlan(_ prompt:String) -> PlanSpec? {
        guard mentions(prompt) else { return nil }
        let raw = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
        let s = compact(raw)
        guard raw.utf8.count <= 512, raw.rangeOfCharacter(from:.controlCharacters) == nil,
              !["/","\\",":","；",";","@","不要","别","不需要","donot","don't"].contains(where:s.contains)
        else { return refusal() }
        if s.contains("跨工程画稿") {
            let head = #"(?:请|请帮我|帮我)?跨工程画稿(?:库)?源轨([0-9]{1,4})"#
            let dest = #"(?:目标轨([0-9]{1,4})|新轨)"#
            let normal = head + #"(画稿|曝光)([0-9]{1,8})"# + dest + #"起帧([0-9]{1,8})帧数([0-9]{1,4})(插入|覆盖)(复用|独立)"#
            var spec: CelExposure.Transfer?
            if let m = StudioPhrases.match(normal,s), let src = Int(m[1]), let slot = Int(m[3]),
               let start = Int(m[5]), let count = Int(m[6]) {
                spec = .init(source:src,destination:Int(m[4]) ?? -1,content:m[2] == "画稿" ? .drawing : .strip,
                             slot:slot,start:start,count:count,insert:m[7] == "插入",reuse:m[8] == "复用")
            } else if let m = StudioPhrases.match(head + "整库" + dest + "(复用|独立)",s), let src = Int(m[1]) {
                spec = .init(source:src,destination:Int(m[2]) ?? -1,content:.library,reuse:m[3] == "复用")
            }
            if let spec {
                guard spec.valid else { return refusal() }
                var plan = PlanSpec(); plan.actions = [Request(.celShelf,shelf:spec).action]
                return plan
            }
        }
        for mode in Mode.allCases {
            let names = aliases[mode] ?? []
            for prefix in ["","请","请帮我","帮我","麻烦","麻烦帮我","please"] where s.hasPrefix(prefix) {
                let text = String(s.dropFirst(prefix.count))
                if names.contains(text) {
                    var plan = PlanSpec(); plan.actions = [Request(mode).action]
                    return plan
                }
            }
        }
        for mode in [Mode.clone,.window] {
            let prefix = mode.title + " 命名 "
            if raw.hasPrefix(prefix) {
                let name = String(raw.dropFirst(prefix.count))
                guard validName(name) else { return refusal() }
                var plan = PlanSpec(); plan.actions = [Request(mode,name:name).action]
                return plan
            }
        }
        return freePlan(prompt) == nil ? refusal() : nil
    }

    /// These short, pathless paraphrases may reach the configured planner.
    /// Keep an independent narrow intent check and the same offline fallback:
    /// a reply cannot add a filename, upload instead of pack, or erase work.
    static func freePlan(_ prompt:String) -> PlanSpec? {
        guard prompt.utf8.count <= 512, mentions(prompt) else { return nil }
        let text = compact(prompt)
        let prefix = "^(?:请|麻烦|请帮我|帮我|麻烦帮我)?(?:把|将|给|为)?"
        let rules: [(Mode,String)] = [
            (.celShelf,"从(?:选中的?|本机的?)?工程包(?:中|里)?(?:导入|复用|拷贝)(?:可编辑的?)?(?:画稿|画格)(?:库)?(?:到当前工程)?"),
            (.clone,"(?:这个|当前)?(?:工程|项目)?(?:做|创建|留|生成|保留)(?:一份|一个)?(?:独立的?|本机的?)?(?:工程副本|项目副本)"),
            (.window,"(?:当前的?)?工程副本(?:放在|在|用)新窗口(?:里|中)?打开"),
            (.pack,"(?:当前的?)?工程(?:和|及|连同)(?:所有|全部)?(?:音源|音频|音轨)(?:一起|一并)?(?:打成|做成|存成|打包为)(?:一个|一份)?工程包"),
            (.cloud,"(?:含有?|包含)?(?:全部|所有)?(?:音轨|音频|音源)?的?工程包备份(?:到|至)icloud(?:云盘)?"),
            (.restore,"从(?:选中的?|本机的?|icloud的?)?工程包(?:中)?恢复(?:一个|一份)?本机副本"),
            (.save,"(?:最近|刚才|上次)?的?导出结果(?:另存|保存)(?:一个|一份)?本机副本"),
            (.share,"(?:准备|生成)(?:上次|最近|刚才)?的?导出结果的?分享副本"),
            (.cancel,"(?:取消|停止)当前导出任务")
        ]
        for (mode,pattern) in rules where text.range(of:prefix + pattern + "$",options:.regularExpression) != nil {
            var plan = PlanSpec(); plan.actions = [Request(mode).action]
            return plan
        }
        return nil
    }

    /// A model may not escalate an ordinary edit to a write or a cloud upload.
    /// Only the exact local intention wins, and never a model-invented name.
    static func checked(_ plan:PlanSpec, prompt:String) -> PlanSpec? {
        guard plan.actions.contains(where:{ $0.preset == id }) || mentions(prompt) else { return nil }
        guard let local = localPlan(prompt) ?? freePlan(prompt), local.actions.count == 1, !plan.clearFirst,
              plan.actions == local.actions else { return refusal() }
        return local
    }
}
