import Foundation

/// Local-only effects are not editor mutations made by an LLM. They have
/// their own intent guard, review and OS boundaries. Reject a mixed family
/// before inspecting any optional argument on a privileged action.
enum StudioLocalEffect {
    static let ids:Set<String> = [StudioRenderPlan.id,StudioFileDesk.id,StudioMedia.id]
    static func valid(_ a:ActionSpec) -> Bool {
        switch a.preset {
        case StudioFileDesk.id: return StudioFileDesk.valid(a)
        case StudioRenderPlan.id: return StudioRenderPlan.valid(a)
        case StudioMedia.id: return StudioMedia.decode(a) != nil
        default: return false
        }
    }
    static func checked(_ plan:PlanSpec,prompt:String) -> PlanSpec? {
        guard plan.actions.contains(where:{ ids.contains($0.preset) }) else { return nil }
        guard !plan.clearFirst, plan.actions.count == 1, let a = plan.actions.first, valid(a) else {
            return refusal()
        }
        switch a.preset {
        case StudioFileDesk.id: return StudioFileDesk.checked(plan,prompt:prompt) ?? refusal()
        case StudioRenderPlan.id: return StudioRenderPlan.checked(plan,prompt:prompt) ?? refusal()
        case StudioMedia.id: return StudioMedia.checked(plan,prompt:prompt)
        default: return refusal()
        }
    }
    static func refusal() -> PlanSpec {
        var p = PlanSpec(); p.reply = "本机文件或渲染操作需单独指定，不能附加其他操作。没有读取文件或提交任务。"; return p
    }
}

/// The wire format has no URL, source name, bytes or recipient. Imported data
/// can only enter via a local file chooser. A changed document invalidates
/// both this request and any already prepared candidate.
enum StudioMedia {
    static let id = "media_pick"
    enum Mode:String, CaseIterable { case psd, psdUpdate, psdMerge, psdArchive, svg, svgArt, sequence, video, replace, compress, prune, movie, movieSound, moviePitch, videoCut, videoSync, videoPitch, routeBind, routeRefresh }
    static let instructions = """
    - media_pick: standalone, reviewed local media choice, no path, name, file contents or other fields. shape psd imports layered PSD including raster masks, closed editable Bézier masks and clipped layers (after acceptance use point_key on exact imported vector mask name); psdUpdate requires value exact existing 1-based PSD batch to refresh pixels only after explicit choice; psdMerge requires value exact existing 1-based PSD batch and explicit intent to merge new layers and the source order, never infer it from a pixel refresh. psdArchive requires the exact 1-based batch in value and an explicit request to merge AND archive missing source layers in hidden editable groups. Never infer archive from psdMerge. No deletion, URL or follow flag; svg imports animated SVG (CSS or declarative SMIL) at playhead; svgArt imports static SVG as editable local vector layers; sequence requires value hold 1..120 project frames; video requires value step 1..120 and to max 1..180 (samples without audio). replace or compress require value exact existing 1-based asset slot. prune requires exact 清理闲置素材. No action commits on model response. A person chooses local files and reviews the resulting native edit. Never invent a file or claim success.
    - media_pick routeBind=登记跨机媒体 (bind verified originals); routeRefresh=刷新跨机媒体 (review changed versions of previously registered files). No arguments, path, filename or watch permission. The user can choose same-name files from multiple folders, assign identical originals to slots locally, then confirm. Never scan a folder or propose an assignment.
    - media_pick movie=导入无声电影, movieSound=导入有声电影; videoCut=重剪视频, videoSync=音画重剪 + reselect same source, both require value=1-based video slot. Only on explicit 保调 use moviePitch=导入保调电影 (with sound) or videoPitch=保调音画重剪 (paired sound; same value slot as videoSync), 50..200% signed, never silently switch pitch mode. All six require integer from,to (0-based inclusive original project-rate ticks on import, local sample indices on recut, max 180), start=destination frame and intensity=signed speed percent (13..800, negative for reverse). Never add audio implicitly.
    """
    static let examples = """
    检查嵌入素材、导入分层 PSD、刷新 PSD 图稿 1、合并 PSD 图层 1、合并 PSD 并归档移除层 1、导入静态 SVG、导入动态 SVG、导入图片序列 每张2帧、导入参考视频 每3帧 最多60张
    导入有声电影 源0到47帧 放到12帧 正放100%、导入无声电影 源0到47帧 放到12帧 正放100%
    重剪视频 1 源4到20帧 放到24帧 倒放50%、音画重剪 1 源4到20帧 放到24帧 倒放50%
    导入保调电影 源0到47帧 放到12帧 正放75%、保调音画重剪 1 源4到20帧 放到24帧 倒放125%
    登记跨机媒体、刷新跨机媒体（支持分次选择不同目录的同名文件）、替换嵌入素材 1、无损压缩素材 1、清理闲置素材。文件由你选择；预演通过后还要确认一次。
    """
    enum Issue: LocalizedError {
        case source, bounds, missing, format, motion, unused, benefit, stale, blocked, mixed, psdMismatch, psdConflict, psdSame, psdStructure, psdInterleave
        var errorDescription:String? {
            switch self {
            case .source: return "请按操作要求选择本机文件，不能传入网址、目录或重复文件。"
            case .bounds: return "超出本次媒体预演的大小、图层或帧数限制，未导入。"
            case .missing: return "素材序号无效。请先「检查嵌入素材」。"
            case .format: return "文件不能完整解码或不符合本次格式，未改动工程。"
            case .motion: return "没有识别到可编辑的 SVG 动画，未作为静帧导入。"
            case .unused: return "没有可清理的闲置素材；图层和跨工程引用占用的素材全部保留。"
            case .benefit: return "无损重压没有节省空间，原件不变。"
            case .stale: return "工程、播放头或当前请求已变化。请重新预演。"
            case .blocked: return "操作需要空闲编辑器，或目标属于受保护的引用、视频或网格缓存。"
            case .psdMismatch: return "PSD 批次、图层标识、分组、尺寸或蒙版不匹配。请核对批次，若源文件确实移除了图层，请单独用「合并 PSD 并归档移除层」预演。"
            case .psdStructure: return "源文件的图层数量或顺序改变。请用「合并 PSD 图层」预演新增和调序；源移除需用「合并 PSD 并归档移除层」另行核对。"
            case .psdInterleave: return "本机图层已重排、嵌入其他内容或缺少可靠定位，不能安全合并。请保留当前编辑，另行导入对照。"
            case .psdConflict: return "图像已在本机被替换或重新关联，不能自动覆盖。请将新版本另行导入。"
            case .psdSame: return "所选 PSD 图稿与当前批次相同，没有改动工程。"
            case .mixed: return "序列各帧尺寸或方向不同，无法保证画面对齐，未导入。"
            }
        }
    }
    struct Request: Equatable {
        let mode: Mode
        let number: Int
        let limit: Int
        let movie: StudioMovie?
        init(movie:StudioMovie) {
            self.mode = movie.mode; self.number = movie.slot; self.limit = movie.last; self.movie = movie
        }
        init(_ mode:Mode, _ number:Int = 0, _ limit:Int = 0) {
            self.mode = mode; self.number = number; self.limit = limit; self.movie = nil
        }
        var action:ActionSpec {
            if let movie { return movie.action }
            var a = ActionSpec(); a.preset = StudioMedia.id; a.shape = mode.rawValue
            a.value = Double(number); a.to = Double(limit); return a
        }
        var structuralPSD: Bool { mode == .psdMerge || mode == .psdArchive }
        var portable: Bool { mode == .routeBind || mode == .routeRefresh }
        var explanation:String {
            switch mode {
            case .movie,.movieSound,.moviePitch,.videoCut,.videoSync,.videoPitch: return movie?.explanation ?? "剪辑参数不完整。"
            case .routeBind: return "请点选与工程指纹完全一致的原件。仅登记相对位置摘要，用于换设备后识别同名新版，不替换画面或声音。"
            case .routeRefresh: return "请选择已登记的同名新版。按相对位置摘要匹配，确认后才替换本机素材；保留动画和混音参数。"
            case .psd: return "导入分层 PSD，保留像素蒙版、闭合贝塞尔矢量蒙版、同组像素剪贴、分组与可见性。按 sRGB 解析，16 位映射到 8 位；智能对象用栅格预览，调整层仅占位。"
            case .psdArchive: return "合并第 \(number) 批的新增、层序和像素。源文件中移除的层会脱离刷新，保留在隐藏的本机组。请逐项核对，确认后才应用；不删除原稿。"
            case .psdMerge: return "合并第 \(number) 批 PSD 的新图层、源顺序和像素。先查看清单与画面，确认后才写入。保留原层绑定、本机名称、形状和动画；不删除旧图层。"
            case .psdUpdate: return "刷新第 \(number) 批 PSD 的图像与蒙版。只更新匹配的像素，保留本机矢量蒙版和动画；源路径变化需另行导入。不会替换层顺序、透明度和混合。结构、尺寸或本机素材有冲突时整批取消。"
            case .svgArt: return "将静态 SVG 基本图形和路径分层导入，保留分组、内联绘制样式、曲线，以及文件内的基本线性或径向渐变和单级裁剪。请选择含 viewBox 或数值宽高、不含脚本和外链的文件。"
            case .svg: return "从播放头导入 CSS 关键帧，或将 SMIL 位移、旋转、缩放、透明度及同拓扑路径变形转换为可编辑轨道。不运行脚本。不支持混合两种动画。"
            case .sequence: return "按文件名自然排序导入同尺寸静态 PNG，每张保持 \(number) 帧，从第 0 帧开始。"
            case .video: return "从第 0 帧开始每 \(number) 个工程帧取一张，最多 \(limit) 张。最长边 900 像素，不导入原声。"
            case .replace: return "将第 \(number) 号素材替换为所选 PNG，保留原图层范围，所有共用此素材的本机图层一起变更。"
            case .compress: return "无损重压第 \(number) 号素材的 PNG 数据；不改变像素或分辨率。只保留更小的结果。"
            case .prune: return "只清除当前工程没有被图层和引用使用的内嵌图像，不删除外部文件。"
            }
        }
        var needsPicker: Bool { mode != .prune && mode != .compress && mode != .videoCut }
        func preflight(in project:Project) throws {
            guard StudioMedia.decode(action) == self else { throw Issue.format }
            if let movie { _ = try movie.schedule(in:project); return }
            if portable {
                let available = PortableMedia.entries(in:project)
                guard available.contains(where:{ $0.stamp != nil && (mode == .routeBind || $0.leaf != nil) })
                else { throw PortableMedia.Problem.unlinked }
            }
            if mode == .psdUpdate || structuralPSD, !StudioMedia.psdBatches(in:project).indices.contains(number-1) {
                throw Issue.psdMismatch
            }
            if mode == .prune, StudioMedia.unused(in:project).isEmpty { throw Issue.unused }
            guard mode == .replace || mode == .compress else { return }
            guard project.assets.indices.contains(number-1) else { throw Issue.missing }
            let asset = project.assets[number-1].id
            let editable = Set(PortableMedia.entries(in:project).compactMap { entry -> UUID? in
                if case .image(let id) = entry.id { return id }; return nil
            })
            guard !project.linkedSceneList.contains(where:{ $0.assets.values.contains(asset) }),
                  !project.layers.contains(where:{ $0.assetID == asset && !editable.contains($0.id) })
            else { throw Issue.blocked }
        }
    }
    /// A Photoshop layer ID is scoped to a document. Neither the ID nor its
    /// name authorizes a file read; a new source always comes from the picker.
    static func psdBatches(in p:Project) -> [UUID] {
        var seen = Set<UUID>()
        return p.layers.compactMap {
            guard let batch = $0.psdBinding?.batch, seen.insert(batch).inserted else { return nil }
            return batch
        }
    }

    static func unused(in p:Project) -> Set<UUID> {
        let used = Set(p.layers.compactMap(\.assetID)).union(p.linkedSceneList.flatMap { $0.assets.values })
        return Set(p.assets.map(\.id)).subtracting(used)
    }
    static func inspect(_ p:Project) -> String {
        let unbound = unused(in:p)
        let count = Dictionary(grouping:p.layers.compactMap(\.assetID),by:{ $0 }).mapValues(\.count)
        var lines = ["嵌入素材 \(p.assets.count) 项 · 闲置 \(unbound.count) 项 · 序号从 1 开始"]
        let reels = StudioMovie.reels(in:p)
        if !reels.isEmpty {
            lines.append("可剪视频 \(reels.count) 轨，样本序号从 0 开始。已有原声配对请用「音画重剪」或「保调音画重剪」。")
            for (i,layer) in reels.prefix(64).enumerated() {
                guard let media = layer.mediaSamples else { continue }
                var detail = "视频第 \(i+1) 轨 · \(media.count) 张 · 每张 \(media.hold) 帧 · \(media.frameClock.label) fps · 原片起点 \(media.originFrame ?? 0)"
                if let play = layer.stageLane?.playback, let cut = play.window {
                    detail += " · \(cut.first)到\(cut.last) " + (cut.reverse ? "倒放" : "正放") + String(format:"%.1f%%",play.rate*100)
                    if cut.sound != nil { detail += " · 原声配对" }
                    if let samples = cut.pitchFrames { detail += " · 保调 \(samples) 采样帧" }
                }
                if let span = layer.stageLane?.span { detail += " · 工程 " + String(format:"%.3f–%.3fs",span.start,span.end) }
                lines.append(detail)
            }
        }
        let batches = psdBatches(in:p)
        if !batches.isEmpty {
            let counts = Dictionary(grouping:p.layers.compactMap { $0.psdBinding?.batch },by:{ $0 }).mapValues(\.count)
            lines.append("可核对 PSD 批次 \(batches.count) 项。仅换像素用「刷新 PSD 图稿 1」，新增或重排用「合并 PSD 图层 1」，源文件中有移除层用「合并 PSD 并归档移除层 1」。")
            for (i,batch) in batches.prefix(64).enumerated() { lines.append("PSD 第 \(i+1) 批 · \(counts[batch] ?? 0) 层") }
        }
        let folders = p.layers.filter { $0.psdArchive?.folder == $0.id }
        if !folders.isEmpty {
            lines.append("本机 PSD 归档 \(folders.count) 组。可在图层面板切换组眼睛，或发送「图层眼睛 组名 显示」。")
            for folder in folders.prefix(64) where folder.name.range(of:#"^归档画稿[0-9]{1,6}$"#,options:.regularExpression) != nil {
                lines.append("\(folder.name) · \(folder.visible ? "组眼睛开" : "组眼睛关")")
            }
        }
        for (i,asset) in p.assets.prefix(256).enumerated() {
            let uses = count[asset.id] ?? 0
            lines.append("#\(i+1) · \(uses) 层 · 内嵌 \(asset.pngBase64.utf8.count) 字节" + (unbound.contains(asset.id) ? " · 闲置" : ""))
        }
        if p.assets.count > 256 { lines.append("仅列出前 256 项。") }
        return lines.joined(separator:"\n")
    }
    static func required(_ mode:String) -> [ActionSpec.CodingKeys] {
        switch mode {
        case "sequence","replace","compress","psdUpdate","psdMerge","psdArchive": return [.value]
        case "video": return [.value,.to]
        case "movie","movieSound","moviePitch": return [.from,.to,.start,.intensity]
        case "videoCut","videoSync","videoPitch": return [.value,.from,.to,.start,.intensity]
        default: return []
        }
    }
    static func decode(_ a:ActionSpec) -> Request? {
        guard a.preset == id, let mode = Mode(rawValue:a.shape),
              let n = Int(exactly:a.value), let end = Int(exactly:a.to) else { return nil }
        let request:Request
        switch mode {
        case .movie,.movieSound,.moviePitch,.videoCut,.videoSync,.videoPitch:
            guard let movie = StudioMovie.decode(a,mode:mode) else { return nil }
            request = Request(movie:movie)
        case .psd,.svg,.svgArt,.prune,.routeBind,.routeRefresh: request = Request(mode)
        case .sequence: guard (1...120).contains(n) else { return nil }; request = Request(mode,n)
        case .video: guard (1...120).contains(n), (1...180).contains(end) else { return nil }; request = Request(mode,n,end)
        case .replace,.compress,.psdUpdate,.psdMerge,.psdArchive: guard (1...32768).contains(n) else { return nil }; request = Request(mode,n)
        }
        return a == request.action ? request : nil
    }
    static func mentions(_ text:String) -> Bool {
        let t = text.lowercased().filter { !$0.isWhitespace }
        if ["跨机媒体","跨设备媒体","跨机素材","导入有声电影","导入保调电影","导入无声电影","重剪视频","音画重剪","嵌入素材","无损压缩素材","清理闲置素材","检查素材序号","刷新psd","更新psd","合并psd","同步psd","分层psd的新图层","分层psd并归档","归档移除层","分层psd的图稿","media_pick","importlayeredpsd","importanimatedsvg","importstaticsvg","导入静态svg","导入分层svg",
            "importpngsequence","importreferencevideo","导入分层","导入动态svg","导入参考视频","导入图片序列","导入png序列"].contains(where:t.contains) { return true }
        return (t.contains("导入") || t.contains("import")) && (t.contains("psd") || t.contains("动态svg") || t.contains("静态svg") || t.contains("分层svg"))
    }
    static func refusal() -> PlanSpec {
        var p = PlanSpec()
        p.reply = "请单独指定素材操作，不提供路径、文件名或网址。可发送「导入分层 PSD」「刷新 PSD 图稿 1」「合并 PSD 图层 1」「合并 PSD 并归档移除层 1」「导入静态 SVG」「导入动态 SVG」「导入图片序列 每张2帧」「导入有声电影 源0到47帧 放到12帧 正放100%」「重剪视频 1 源4到20帧 放到24帧 倒放50%」「保调音画重剪 1 源4到20帧 放到24帧 正放75%」或「检查嵌入素材」。"
        return p
    }
    static func localPlan(_ raw:String) -> PlanSpec? {
        guard mentions(raw) else { return nil }
        var t = raw.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
        guard t.utf8.count <= 384, t.rangeOfCharacter(from:.controlCharacters) == nil,
              !["/","\\",";","；","@","：",":","不要","不想","别","并且","然后","don't","do not"].contains(where:t.lowercased().contains)
        else { return refusal() }
        if ["检查嵌入素材","检查素材序号"].contains(t) || freePlan(raw) != nil { return nil }
        if let prefix = ["请帮我","请","帮我","麻烦","please "].first(where:t.lowercased().hasPrefix) {
            t = String(t.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces)
        }
        let key = t.lowercased().filter { !$0.isWhitespace }
        let request:Request
        switch key {
        case "导入分层psd","导入psd","importlayeredpsd","导入带矢量蒙版的psd","导入带矢量蒙版的分层psd": request = Request(.psd)
        case "导入动态svg","importanimatedsvg": request = Request(.svg)
        case "导入静态svg","导入分层svg","importstaticsvg": request = Request(.svgArt)
        case "清理闲置素材": request = Request(.prune)
        case "登记跨机媒体","登记同名跨机媒体","登记跨设备媒体","登记跨机素材": request = Request(.routeBind)
        case "刷新跨机媒体","刷新同名跨机媒体","刷新跨设备媒体","刷新跨机素材": request = Request(.routeRefresh)
        default:
            if let movie = StudioMovie.command(t,conversational:false) { request = Request(movie:movie) }
            else if let m = StudioPhrases.match(#"合并\s*PSD\s*并归档移除层\s*([1-9][0-9]{0,4})"#,t), let n = Int(m[1]) {
                request = Request(.psdArchive,n)
            } else if let m = StudioPhrases.match(#"(?:合并|同步)\s*PSD\s*(?:图层|结构)\s*([1-9][0-9]{0,4})"#,t), let n = Int(m[1]) {
                request = Request(.psdMerge,n)
            } else if let m = StudioPhrases.match(#"(?:刷新|更新)\s*PSD\s*图稿\s*([1-9][0-9]{0,4})"#,t), let n = Int(m[1]) {
                request = Request(.psdUpdate,n)
            } else if let m = StudioPhrases.match(#"导入(?:图片|PNG)序列\s*每张\s*([1-9][0-9]{0,2})帧"#,t), let n = Int(m[1]) {
                request = Request(.sequence,n)
            } else if let m = StudioPhrases.match(#"导入参考视频\s*每\s*([1-9][0-9]{0,2})帧\s*最多\s*([1-9][0-9]{0,2})张"#,t),
                      let n = Int(m[1]), let end = Int(m[2]) { request = Request(.video,n,end) }
            else if let m = StudioPhrases.match(#"(替换嵌入素材|无损压缩素材)\s*([1-9][0-9]{0,4})"#,t), let n = Int(m[2]) {
                request = Request(m[1] == "替换嵌入素材" ? .replace : .compress,n)
            } else { return refusal() }
        }
        guard decode(request.action) != nil else { return refusal() }
        var p = PlanSpec(); p.actions = [request.action]; return p
    }
    /// Only a short, path-free utterance can go to a provider. Its reply
    /// cannot substitute a different operation, count, asset or target.
    static func freePlan(_ prompt:String) -> PlanSpec? {
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！？!?")))
        guard t.utf8.count <= 256, t.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        let request:Request
        if let movie = StudioMovie.command(t,conversational:true) { request = Request(movie:movie) }
        else if let m = StudioPhrases.match(#"(?:请|麻烦|能否)?(?:帮我)?(?:为|给)(?:这个|当前)工程(登记|刷新)(?:同名)?(?:跨机媒体|跨设备媒体|跨机素材)"#,t) {
            request = Request(m[1] == "登记" ? .routeBind : .routeRefresh)
        }
        else if let m = StudioPhrases.match(#"(?:请|麻烦|能否)?(?:帮我)?(?:将|把)(分层\s*PSD|动态\s*SVG|静态\s*SVG|分层\s*SVG)\s*(?:导入|导入到|导入至)(?:当前|这个)工程(?:里|中|吗)?"#,t) {
            request = Request(m[1].lowercased().contains("psd") ? .psd : (m[1].contains("动态") ? .svg : .svgArt))
        } else if let m = StudioPhrases.match(#"(?:请|麻烦)?(?:帮我)?合并第([1-9][0-9]{0,4})批分层\s*PSD\s*并归档源文件移除的图层"#,t), let n = Int(m[1]) {
            request = Request(.psdArchive,n)
        } else if let m = StudioPhrases.match(#"(?:请|麻烦)?(?:帮我)?合并第([1-9][0-9]{0,4})批分层\s*PSD\s*的新图层(?:和|及)(?:顺序|层序)"#,t), let n = Int(m[1]) {
            request = Request(.psdMerge,n)
        } else if let m = StudioPhrases.match(#"(?:请|麻烦)?(?:帮我)?(?:更新|刷新)第([1-9][0-9]{0,4})批分层\s*PSD\s*的图稿"#,t), let n = Int(m[1]) {
            request = Request(.psdUpdate,n)
        } else if let m = StudioPhrases.match(#"(?:请|麻烦)?(?:帮我)?导入图片序列[，,]\s*每张(?:显示|停留)([1-9][0-9]{0,2})帧"#,t), let n = Int(m[1]) {
            request = Request(.sequence,n)
        } else if let m = StudioPhrases.match(#"(?:请|麻烦)?(?:帮我)?导入参考视频[，,]\s*每([1-9][0-9]{0,2})帧取一张[，,]\s*最多([1-9][0-9]{0,2})张"#,t),
                  let n = Int(m[1]), let end = Int(m[2]) { request = Request(.video,n,end) }
        else if let m = StudioPhrases.match(#"(?:请|麻烦)?(?:帮我)?(?:把|将)第([1-9][0-9]{0,4})个嵌入素材(无损压缩|换成新图)"#,t),
                let n = Int(m[1]) { request = Request(m[2] == "无损压缩" ? .compress : .replace,n) }
        else { return nil }
        guard decode(request.action) != nil else { return nil }
        var p = PlanSpec(); p.actions = [request.action]; return p
    }
    static func checked(_ plan:PlanSpec,prompt:String) -> PlanSpec {
        guard let local = localPlan(prompt) ?? freePlan(prompt), !plan.clearFirst, plan.actions.count == 1,
              local.actions == plan.actions else { return refusal() }
        return local
    }
}
