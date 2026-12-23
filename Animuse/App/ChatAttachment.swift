import Foundation

/// Local, per-composer input. No paths, security scopes, Photos identifiers
/// or provider filenames survive the selection. Not Codable or a planner tool.
struct ChatAttachment: Identifiable {
    enum Issue: LocalizedError {
        case unsupported, limit, sequence, audio, voice, reference, document, roles, ambiguous, changed, decode, preview, busy, combined, plateCuts, switchTable
        case filmClock, plateClock, actorSource, decodedBudget, movieBudget
        var errorDescription: String? {
            switch self {
            case .unsupported: return "支持照片、视频、音频、SVG、PSD、EXR、OBJ、口型切换表 .dat、Moho 和 Animuse 工程。"
            case .limit: return "每条消息最多 6 个附件、合计 128 MiB。请缩小或拆分后重试。"
            case .sequence: return "请选择最多 120 张同方向、同尺寸的静态图片作为序列，并使用不同的文件名。"
            case .audio: return "声音超出混音限制或无法解码，请检查音频、工程长度及本地音源。"
            case .voice: return "口型同步需要已有工程中唯一可编辑的嘴型切换层。也可以点音频改为「只混音」。"
            case .reference: return "请只附一段参考视频或图片序列，或在「视频面捕」后明确指定序列名。"
            case .document: return "工程请单独发送，打开后再输入制作要求。不会覆盖原工程。"
            case .roles: return "短片最多支持 3 个素材角色。可点附件改为背景，或移除多余素材。"
            case .actorSource: return "角色素材没有可独立引用的顶层图层。请检查分层结构，或先单独导入到画布。"
            case .filmClock: return "附件与成片时钟不符。剧情成片支持 6–60 整秒、24 fps；请检查片长或逐镜时长。"
            case .plateClock: return "背景无法对齐分镜。需要 3–24 镜，第一镜从第 0 帧开始，切点须按帧递增且在片长内。"
            case .decodedBudget: return "素材转换成工程内嵌图片后合计超过 128 MiB，本次未导入。请降低分辨率或减少素材。"
            case .movieBudget: return "视频抽帧无法生成完整的 96 MiB 以内 PNG 缓存，本次未导入。请缩小视频或改用静帧。"
            case .ambiguous: return "请点图片选择角色或背景，也可以写「第 1 张图作角色，第 2 张图作背景」。"
            case .changed: return "编辑内容或草稿已变化，未应用附件。请检查后重新发送。"
            case .decode: return "素材未能完整解码，未写入。请检查格式、尺寸和可用空间。"
            case .preview: return "附件和预演指令不会直接改动画布。请说明要预演的短片，或单独发送附件。"
            case .busy: return "还有制作、录制或导出任务进行中。附件已保留。"
            case .combined: return "暂不支持直接用这个附件制作短片，请先单独发送到画布。"
            case .switchTable: return "口型切换表 .dat 请单独附在一条消息里，不要混入其它素材。"
            case .plateCuts: return "背景素材多于分镜，无法按镜头完整分配。请减少背景素材，或要求更多镜头后重试。"
            }
        }
    }

    enum Kind: String {
        case photo = "图片", movie = "视频", sequence = "序列", audio = "音频"
        case switchTable = "口型表 .dat"
        case psd = "PSD", svg = "SVG", exr = "EXR", obj = "OBJ", moho = "Moho", project = "工程", pack = "工程包"

        init(suffix: String) throws {
            switch suffix.lowercased() {
            case "png","jpg","jpeg","jpe","heic","heif","avif","tiff","tif","webp","gif","bmp": self = .photo
            case "mp4","mov","m4v": self = .movie
            case "wav","aiff","aif","m4a","mp3","aac","caf","flac","alac": self = .audio
            case "dat": self = .switchTable
            case "psd": self = .psd
            case "svg": self = .svg
            case "exr": self = .exr
            case "obj": self = .obj
            case "moho","mohoproj": self = .moho
            case "animuse","json": self = .project
            case "animuse-pack","zip": self = .pack
            default: throw Issue.unsupported
            }
        }

        var document: Bool { self == .moho || self == .project || self == .pack }
        var budget: Int {
            switch self {
            case .photo, .moho: return 32 * 1_048_576
            case .psd, .sequence: return 96 * 1_048_576
            case .svg, .switchTable: return 1_048_576
            case .obj: return 2 * 1_048_576
            default: return MediaIdentity.byteLimit
            }
        }
        var initial: Role {
            switch self {
            case .photo, .movie, .sequence, .exr: return .background
            case .psd, .svg: return .actor
            case .audio: return .sound
            case .obj: return .mesh
            case .switchTable: return .timing
            case .project, .moho, .pack: return .open
            }
        }
    }
    enum Role: String { case actor = "角色", background = "背景", sound = "混音", voice = "同步口型", open = "打开副本", mesh = "网格", timing = "本机预演" }

    let id = UUID()
    let kind: Kind
    let inputs: [PortableMediaFiles.Snapshot]
    private(set) var studio:StudioMotionAsset?
    private var studioBytes:Int=0
    init(studio asset:StudioMotionAsset,bytes:Int)throws {
        guard (1...8*1024*1024).contains(bytes) else {throw Issue.limit}
        kind = .project;inputs=[];studio=asset;studioBytes=bytes;role=asset.header.role == .actor ? .actor:.background;roleWasChosen=true
    }
    var role: Role
    var roleWasChosen = false
    var opensDocument: Bool { kind.document && role == .open }
    var byteCount: Int { inputs.reduce(studioBytes) { $0 + $1.bytes.count } }
    var title: String { studio != nil ? "分层原画" : (kind == .sequence ? "\(inputs.count) 张序列" : kind.rawValue) }
    var summary: String { title + " · " + role.rawValue }
    static let maximum = 6

    init(_ inputs: [PortableMediaFiles.Snapshot], sequence: Bool = false) throws {
        guard let first = inputs.first, sequence ? inputs.count <= 120 : inputs.count == 1 else { throw Issue.sequence }
        let kind = sequence ? .sequence : try Kind(suffix:first.suffix)
        var remaining = kind.budget
        for data in inputs {
            let actual = try Kind(suffix:data.suffix)
            guard !sequence || actual == .photo else { throw Issue.sequence }
            guard data.bytes.count > 0, data.bytes.count <= min(remaining,actual.budget) else { throw Issue.limit }
            remaining -= data.bytes.count
        }
        self.inputs = inputs; self.kind = kind; role = kind.initial
    }

    static func validate(_ items: [Self]) throws {
        guard (1...maximum).contains(items.count), items.reduce(0,{ $0+$1.byteCount }) <= MediaIdentity.byteLimit else { throw Issue.limit }
        guard items.allSatisfy({v in guard let a=v.studio else {return true};return v.inputs.isEmpty && v.role==(a.header.role == .actor ? .actor:.background) && !v.opensDocument}) else {throw Issue.unsupported}
        guard !items.contains(where: { $0.kind == .switchTable }) || items.count == 1 else { throw Issue.switchTable }
        guard !items.contains(where: \.opensDocument) || items.count == 1 else { throw Issue.document }
        guard items.filter({ $0.role == .voice }).count <= 1 else { throw Issue.voice }
        guard items.allSatisfy({ $0.role == $0.kind.initial || ($0.kind == .photo && $0.role == .actor) ||
                                 ($0.kind == .audio && $0.role == .voice) ||
                                 ($0.kind == .moho && $0.role == .actor) || ($0.studio != nil && $0.role == ($0.studio?.header.role == .actor ? .actor:.background)) }) else {
            throw Issue.unsupported
        }
    }

    /// Only explicit photo instructions are interpreted locally. Picker
    /// choices win; names, metadata and photo contents never enter the prompt.
    static func filmInputs(_ items: [Self], prompt: String) throws -> [Self] {
        let indices = items.indices.filter { items[$0].kind == .photo }
        guard !indices.isEmpty else { return items }
        var result = items, assigned = [Int:Role]()
        let text = FilmAgentStory.routingBrief(prompt).lowercased().filter { !$0.isWhitespace }
        let values = ["一","二","三","四","五","六"]
        func choose(_ index: Int, _ role: Role) throws {
            guard !result[index].roleWasChosen else { return }
            guard assigned[index] == nil || assigned[index] == role else { throw Issue.ambiguous }
            assigned[index] = role
            result[index].role = role
        }
        let actor = #"(?:里|中|上)?(?:的)?(?:人物|人像|主体|人|猫|狗|小猫|小狗|角色)?(?:扮演|当作|作为|当成|变成|用作|做成|当|作|做)(?:影片的|短片的|我的)?(?:主角|角色|演员)"#
        let scene = #"(?:扮演|当作|作为|当成|变成|用作|做成|当|作|做)(?:影片的|短片的|我的)?(?:场景|背景|底图)"#
        for i in 0..<maximum {
            let id = "(?:第(?:\(i+1)|\(values[i]))张(?:参考图|图片|照片|图)?)"
            let a = text.range(of:id+actor,options:.regularExpression) != nil
            let b = text.range(of:id+scene,options:.regularExpression) != nil
            if a || b {
                guard indices.indices.contains(i) else { throw Issue.ambiguous }
                if a { try choose(indices[i],.actor) }
                if b { try choose(indices[i],.background) }
            }
        }
        let photo = #"(?:这张(?:参考图|照片|图片|图)?|参考图|照片|图片|上传的图)"#
        let motion = #"(?:侧身|侧面|侧着身|侧着|向左|向右|往左|往右|朝左|朝右|先){0,3}(?:动起来|走|跑|跳)"#
        let subject = #"(?<!不要)(?<!禁止)(?<!无需)(?<!不必)(?<!别)让(?:这张)?(?:参考图|照片|图片|附图|图)(?:里|中|上)?的?(?:人物|人像|主体|人|角色|猫|狗|小猫|小狗)"#
        if assigned.isEmpty,
           text.range(of:photo+actor,options:.regularExpression) != nil ||
           text.range(of:subject+motion,options:.regularExpression) != nil ||
           text.contains("photoastheactor") || text.contains("imageasthecharacter") {
            if indices.count == 1 { try choose(indices[0],.actor) }
            else if !indices.contains(where:{ result[$0].roleWasChosen && result[$0].role == .actor }) { throw Issue.ambiguous }
        }
        return result
    }

    static func read(_ urls: [URL], sequence: Bool, remaining: Int, available: Int) throws -> [Self] {
        guard !urls.isEmpty, available > 0, urls.count <= (sequence ? 120 : available) else {
            throw sequence ? Issue.sequence : Issue.limit
        }
        let files = sequence ? urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } : urls
        var batch = [PortableMediaFiles.Snapshot]()
        var budget = min(remaining,sequence ? Kind.sequence.budget : MediaIdentity.byteLimit)
        for (i,url) in files.enumerated() {
            try Task.checkCancellation()
            if sequence && i > 0 && files[i-1].lastPathComponent.localizedStandardCompare(url.lastPathComponent) == .orderedSame {
                throw Issue.sequence
            }
            let kind = try Kind(suffix:url.pathExtension)
            guard !sequence || kind == .photo else { throw Issue.sequence }
            let snapshot = try PortableMediaFiles.snapshot(url,remaining:min(kind.budget,budget))
            guard try Kind(suffix:snapshot.suffix) == kind else { throw Issue.changed }
            batch.append(snapshot)
            budget -= snapshot.bytes.count
        }
        return sequence ? [try Self(batch,sequence:true)] : try batch.map { try Self([$0]) }
    }
}

/// Prepared pixels are embedded in ordinary Animuse image/switch layers.
/// A movie keeps its own frame clock and fingerprint. The film compositor
/// clips it to its assigned span and never stretches the requested runtime.
struct ChatPlate {
    let frames: [ImageSequence.Frame]
    let stamps: [MediaIdentity]
    let movie: Bool
    let hold: Int
    /// Film-only: do not lengthen a 91-tick source to 92 ticks just
    /// because the switch cache samples every other tick.
    var loopTicks: Int? = nil

    private func playback(for span:StageLane.Span, clock:FrameClock) throws -> StageLane.Playback {
        var play = StageLane.Playback(loop:true)
        guard let ticks = loopTicks else { return play }
        guard ticks > 0 else { throw ChatAttachment.Issue.plateClock }
        let pad = frames.count * hold - ticks
        guard (0..<hold).contains(pad),
              let length = clock.count(seconds:span.end - span.start) else { throw ChatAttachment.Issue.plateClock }
        guard pad > 0, length > ticks else { return play }
        // Skip only the cache padding at each wrap, not the last picture.
        // At 24 fps padding requires >90 ticks, hence <=15 skips in 60s.
        // EditorialClock operates on elapsed lane time, including cutaways.
        var edit = EditorialClock()
        guard (length - 1) / ticks <= 256 else { throw ChatAttachment.Issue.plateClock }
        for tick in stride(from:ticks,to:length,by:ticks) {
            edit.steps.append(.init(at:clock.seconds(tick),delta:-clock.seconds(pad)))
        }
        play.clock = edit
        return play
    }

    func install(in p: inout Project, name: String, fill: Bool, order: Int? = nil,
                 span: StageLane.Span? = nil) throws -> UUID {
        guard let first = frames.first, (1...180).contains(frames.count), (1...240).contains(hold),
              first.width > 0, first.height > 0, max(first.width,first.height) <= 16384,
              frames.allSatisfy({ $0.width == first.width && $0.height == first.height && !$0.pngBase64.isEmpty }),
              (movie ? stamps.count == 1 : stamps.isEmpty || stamps.count == frames.count),
              p.maxOrder < Int.max - 100, p.layers.count + frames.count + 1 <= 32768,
              (1...240).contains(p.fps), span?.valid != false else { throw ChatAttachment.Issue.sequence }
        let center = Vec2(p.canvasWidth/2,p.canvasHeight/2)
        let ratio = fill ? max(p.canvasWidth/first.width,p.canvasHeight/first.height)
                         : min(1,min(p.canvasWidth*0.75/first.width,p.canvasHeight*0.8/first.height))
        let bounds = Rect(center:center,size:Vec2(first.width*ratio,first.height*ratio))
        let root: Int
        if !movie && frames.count == 1 {
            let asset = Asset(name:name,pngBase64:first.pngBase64)
            p.assets.append(asset)
            var layer = Layer(name:name,kind:.image,order:order ?? p.maxOrder+10,assetID:asset.id,pivot:center,bounds:bounds)
            layer.externalMedia = stamps.first
            root = p.layers.count
            p.layers.append(layer)
        } else {
            let duration = p.duration
            let begin = p.layers.count
            guard let sequence = ImageSequence.build(project:&p,frames:frames,fps:p.fps,hold:hold,name:name),
                  let index = p.layerIndex(sequence.id) else { throw ChatAttachment.Issue.decode }
            root = index
            if span != nil { p.duration = duration }
            if let order { p.layers[root].order = order }
            for i in begin..<p.layers.count {
                p.layers[i].bounds = bounds
                if !movie, i != root, !stamps.isEmpty { p.layers[i].externalMedia = stamps[i-begin] }
            }
            if movie {
                try PortableMedia.identifyVideo(sequence.id,in:&p,fps:p.fps,hold:hold,stamp:stamps.first)
                if let span {
                    let play = try playback(for:span,clock:p.frameClock)
                    p.layers[root].stageLane = .video(span:span,playback:play)
                }
            } else if let span {
                for i in p.layers[root].anim.switchIndex.keys.indices {
                    p.layers[root].anim.switchIndex.keys[i].time += span.start
                }
            }
        }
        if let span, !movie {
            var keys = [Keyframe]()
            if span.start > 0 { keys.append(Keyframe(time:0,value:0,easing:.segmentStep)) }
            keys.append(Keyframe(time:span.start,value:1,easing:.segmentStep))
            if span.end < p.duration { keys.append(Keyframe(time:span.end,value:0,easing:.segmentStep)) }
            p.layers[root].anim.opacity.keys = keys
        }
        return p.layers[root].id
    }
}

/// A staged import owns ONLY fresh, private audio copies. Cancellation,
/// replacement, preview-only playback and stale imports must not leak them.
final class ChatAttachmentStage {
    private(set) var project: Project
    private(set) var actorIDs = [UUID]()
    private enum Backdrop {case pixels(ChatPlate),vector(StudioMotionAsset)}
    private var backgroundOrder=[Backdrop]()
    var backdropCount:Int {backgroundOrder.count}
    var backdrops:[ChatPlate] {backgroundOrder.compactMap{if case let .pixels(p)=$0 {return p};return nil}}
    private(set) var focus: UUID?
    private var references = [UUID]()
    private(set) var notes = [String]()
    private var written = [URL]()
    private var committed = false

    init(_ source: Project) { project = source }
    deinit { discard() }
    func own(_ file: URL) { written.append(file) }
    func finish(_ keep: Bool, adopted: Project? = nil) {
        guard keep else { discard(); return }
        if let adopted {
            // Narration can reprint a mix after these stems were prepared.
            // Never leave the superseded, temporary master in Documents.
            var used = Set((adopted.audioArrangement?.fileClips ?? []).map { $0.source.fileName })
            if let track = adopted.audio { used.insert(track.fileName) }
            for url in written where !used.contains(url.lastPathComponent) {
                try? FileManager.default.removeItem(at:url)
            }
        }
        committed = true
        written = []
    }
    private func discard() {
        if !committed { for file in written { try? FileManager.default.removeItem(at:file) } }
        written = []
    }
    func replace(_ p: Project, focus: UUID? = nil) { project = p; self.focus = focus ?? self.focus }
    func note(_ text: String) { notes.append(text) }
    func useActor(_ id: UUID) throws {
        guard actorIDs.count < 3 else { throw ChatAttachment.Issue.roles }
        guard let l = project.layer(id), l.parentID == nil else { throw ChatAttachment.Issue.actorSource }
        _ = try LayerTransfer(id,from:project)
        actorIDs.append(id)
    }
    func stage(_ plate: ChatPlate, film: Bool, role: ChatAttachment.Role, name: String) throws {
        if film, role == .background { backgroundOrder.append(.pixels(plate)); return }
        let id = try plate.install(in:&project,name:name,fill:false)
        if film { try useActor(id) }
        if !film && plate.frames.count > 1 { references.append(id) }
        focus = id
    }

    func stageArt(_ asset:StudioMotionAsset,film:Bool,name:String)throws {
        if film && asset.header.role == .background {backgroundOrder.append(.vector(asset));return}
        var copy=project
        let id=try asset.paste(into:&copy,name:name,background:asset.header.role == .background)
        let old=project;project=copy
        do {if film {try useActor(id);note("原画角色作为本机分层矢量使用；未生成骨骼或口型。")};focus=id}
        catch {project=old;throw error}
    }

    /// Only a just-staged picture chosen as a film actor can take this
    /// on-device path. An uncertain silhouette is never labelled as a rig.
    func prepareFilmActor(_ plan:FilmReferenceRig.Plan?, id:UUID) {
        if let plan {
            var draft = project
            if (try? FilmReferenceRig.bind(plan,to:id,in:&draft)) != nil {
                project = draft
                note("已在本机为已有侧面角色建立可编辑骨架：双腿、膝关节、落脚点" +
                     (plan.arms.isEmpty ? "；未可靠识别手臂，未自动配手臂动作。" : "和 \(plan.arms.count) 条清晰手臂。"))
                return
            }
        }
        if let i = project.layerIndex(id) { project.layers[i].tags.append(FilmReferenceRig.flat) }
        note("未确认清晰的单人全身侧面和双脚，保留已有图像用于整体表演，不会把正面图当成侧面走路。")
    }

    /// For an unnamed face capture the chosen source must not depend on
    /// which side of the movie chip the user put a target portrait on.
    func focusForSubmission(_ command: String) throws -> UUID? {
        guard command.range(of:#"^(?:视频面捕|视频转面捕|视频表情迁移)[\s：:]*(?:$|[｜|])"#,options:.regularExpression) != nil
        else { return focus }
        guard references.count == 1 else { throw ChatAttachment.Issue.reference }
        return references[0]
    }

    /// Each backdrop is active for one or more consecutive, complete shots.
    /// Choose the nearest existing cut to an even allocation (ties earlier),
    /// reserving one shot per remaining source. Never cut within a shot.
    static func backdropSpans(_ count:Int, in film:Project) throws -> [StageLane.Span] {
        guard count != 0 else { return [] }
        let clock = film.frameClock
        guard clock == FrameClock(nominal:FilmAgentStory.frameRate),
              let seconds = Int(exactly:film.duration), FilmAgentStory.storySeconds.contains(seconds),
              let ticks = clock.count(seconds:film.duration) else { throw ChatAttachment.Issue.filmClock }
        guard count > 0, let markers = film.markers, FilmAgentStory.storyShots.contains(markers.count),
              markers.count <= seconds * 2 else {
            throw ChatAttachment.Issue.plateClock
        }
        let starts = try markers.map { marker -> Int in
            guard let frame = Int(exactly:(marker.time * clock.rate).rounded()),
                  (0..<ticks).contains(frame), abs(clock.seconds(frame) - marker.time) < 1e-7 else {
                throw ChatAttachment.Issue.plateClock
            }
            return frame
        }
        guard starts.first == 0, zip(starts,starts.dropFirst()).allSatisfy({ $0 < $1 }) else {
            throw ChatAttachment.Issue.plateClock
        }
        guard count <= starts.count else { throw ChatAttachment.Issue.plateCuts }
        let cuts = starts + [ticks]
        var first = 0
        return (0..<count).map { index in
            let last: Int
            if index + 1 == count { last = starts.count }
            else {
                let candidates = (first + 1)...(starts.count - (count - index - 1))
                let target = ticks * (index + 1)
                // Compare exact rational distances without a fractional-frame tie.
                last = candidates.min { abs(count * cuts[$0] - target) < abs(count * cuts[$1] - target) }!
            }
            defer { first = last }
            return .init(start:clock.seconds(cuts[first]),end:clock.seconds(cuts[last]))
        }
    }

    /// Native actors and contact shadows stay ahead of the shot-aligned plates.
    @discardableResult
    func decorate(_ film: inout Project, assignments:[Int] = []) throws -> [String] {
        guard film.frameClock == project.frameClock, film.duration == project.duration else {
            throw ChatAttachment.Issue.filmClock
        }
        let named = !assignments.isEmpty
        if named {
            guard FilmAgentStory.storyShots.contains(assignments.count),
                  assignments.count == film.markers?.count, Set(assignments) == Set(backgroundOrder.indices)
            else { throw ChatAttachment.Issue.plateClock }
        }
        let spans = try Self.backdropSpans(named ? assignments.count : backdropCount,in:film)
        var notes = [String]()
        var p = film
        for (i,entry) in backgroundOrder.enumerated() {
            try Task.checkCancellation()
            // One image/cache per attachment. A returning set reuses the
            // very same layer; its native source clock runs while off camera.
            let first = assignments.firstIndex(of:i) ?? i
            let last = assignments.lastIndex(of:i) ?? i
            let span = StageLane.Span(start:spans[first].start,end:spans[last].end)
            let name = "对话背景 \(i+1)"
            let id:UUID,animated:ChatPlate?
            switch entry {
            case let .pixels(plate):
                id=try plate.install(in:&p,name:name,fill:true,order:-354+i,span:span)
                animated=(plate.movie || plate.frames.count>1) ? plate:nil
            case let .vector(asset):
                id=try asset.paste(into:&p,name:name,background:true);animated=nil
                guard let k=p.layerIndex(id) else {throw StudioMotionAsset.Fault.loss}
                p.layers[k].order = -354+i
                if span.start>0 {p.layers[k].anim.opacity.setKey(time:0,value:0,easing:.segmentStep)}
                p.layers[k].anim.opacity.setKey(time:span.start,value:1,easing:.segmentStep)
                if span.end<p.duration {p.layers[k].anim.opacity.setKey(time:span.end,value:0,easing:.segmentStep)}
            }
            if named {
                guard let root = p.layerIndex(id) else { throw ChatAttachment.Issue.decode }
                var gates = [TimelineBlock.Gate]()
                var visible = true
                for j in first...last where (assignments[j] == i) != visible {
                    visible = assignments[j] == i
                    gates.append(.init(time:spans[j].start,shown:visible))
                }
                if !gates.isEmpty {
                    p.layers[root].timelineBlock = TimelineBlock(gates:gates)
                    if animated != nil { notes.append(name + " 切出后继续计时，切回不重播。") }
                }
            }
            if let plate=animated {
                let samples = plate.loopTicks ?? (plate.frames.count * plate.hold)
                let frames = Int(((span.end - span.start) * film.frameRate).rounded())
                if samples < frames {
                    notes.append(name + (plate.movie ? " 每 \(samples) 帧循环。" : " 序列播完后停在最后一张。"))
                } else if samples > frames {
                    notes.append(name + " 按切点显示前 \(frames) 帧，保留其余已导入画面。")
                }
            }
        }
        if let audio = project.audio {
            p.audio = audio; p.audioArrangement = project.audioArrangement
        }
        try ProjectFile.validate(p)
        film = p
        return notes
    }
}
