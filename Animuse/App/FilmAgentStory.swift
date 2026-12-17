import Foundation

/// Local, deterministic directing is a distinct path, not a claim that a model responded.
/// The short-film character rig and DirectorStage remain editable in the project after export.
enum FilmAgentStory {
    // The composer, attachment importer and final plate layout must agree
    // with the director. Plain short-film prompts still use a 30s ceiling.
    static let storySeconds = 6...60
    static let storyShots = 3...24
    static let frameRate = 24

    struct Script {
        var board: DirectorBoard
        var sources: [DirectorStage.Source]
        var scenic = false
        var originalSets: [String:DirectorScenery]? = nil
        var originalProps: [String:DirectorPropDrawing]? = nil
        var shotRepair: DirectorShotRepair? = nil
    }

    /// A user-owned shot clock, separate from the prose sent to the director.
    /// Individual cuts can be frame-exact at 24 fps. The existing renderer
    /// still requires an integral total number of seconds.
    struct ShotTiming {
        let frames: [Int]
        var total: Int { frames.reduce(0,+)/24 }

        private static let prefix = #"^(?:剧情成片|故事成片)[（(]镜头(?:时长|帧数)\s*[：:=]"#
        private static let framePrefix = #"^(?:剧情成片|故事成片)[（(]镜头帧数\s*[：:=]"#
        static func claims(_ raw:String) -> Bool {
            DirectorRequest.withoutLocalPrefix(raw).range(of:prefix,options:.regularExpression) != nil
        }

        static func fields(_ raw:String) -> (durations:String,body:String)? {
            let text = DirectorRequest.withoutLocalPrefix(raw)
            let pattern = prefix + #"([^）)\r\n]{1,256})[）)]\s*[:：]"#
            guard let re = try? NSRegularExpression(pattern:pattern),
                  let m = re.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
                  let header = Range(m.range,in:text),let values = Range(m.range(at:1),in:text)
            else { return nil }
            return (String(text[values]),String(text[header.upperBound...]).trimmingCharacters(in:.whitespacesAndNewlines))
        }

        static func parse(_ raw:String) throws -> Self? {
            guard claims(raw) else { return nil }
            let problem = DirectionFailure("逐镜时长格式：剧情成片（镜头时长：1.5秒、2.5秒、2秒）或（镜头帧数：36、60、48帧）：三句剧情。24 fps，每镜至少24帧，3–24镜，总长6–60整秒；小数秒必须准确落在画格上。")
            let frameMode = DirectorRequest.withoutLocalPrefix(raw).range(of:framePrefix,options:.regularExpression) != nil
            let unit = frameMode ? "帧" : "秒"
            guard let fields = fields(raw) else { throw problem }
            let normalized = fields.durations.applyingTransform(.fullwidthToHalfwidth,reverse:false) ?? fields.durations
            let parts = normalized.components(separatedBy:CharacterSet(charactersIn:"、,，､"))
                .map { $0.trimmingCharacters(in:.whitespaces) }
            guard FilmAgentStory.storyShots.contains(parts.count), parts.last?.hasSuffix(unit) == true else { throw problem }
            let values = parts.compactMap { token -> Int? in
                let s = (token.hasSuffix(unit) ? String(token.dropLast(unit.count)) : token).trimmingCharacters(in:.whitespaces)
                if frameMode {
                    guard s.range(of:#"^[1-9][0-9]{0,3}$"#,options:.regularExpression) != nil,
                          let frames = Int(s), (24...1440).contains(frames) else { return nil }
                    return frames
                }
                // Exact rational conversion, no floating-point rounding at a cut.
                guard s.range(of:#"^[1-9][0-9]?(?:\.[0-9]{1,6})?$"#,options:.regularExpression) != nil else { return nil }
                let fields = s.components(separatedBy:".")
                guard let whole = Int(fields[0]) else { return nil }
                let fraction = fields.count == 2 ? fields[1] : ""
                let scale = fraction.reduce(1) { n,_ in n*10 }
                let numerator = (whole*scale + (Int(fraction) ?? 0))*24
                guard numerator % scale == 0, (24...1440).contains(numerator/scale) else { return nil }
                return numerator/scale
            }
            let total = values.reduce(0,+)
            guard values.count == parts.count, total % 24 == 0,
                  FilmAgentStory.storySeconds.contains(total / 24) else { throw problem }
            return Self(frames:values)
        }

        func apply(_ source:DirectorBoard) throws -> DirectorBoard {
            guard source.shots.count == frames.count else {
                throw DirectionFailure("逐镜时长数量与分镜不一致，不能增删镜头或自动改时长。")
            }
            var board = source
            board.lockedShotFrames = frames
            return board
        }
    }

    /// Only a leading duration followed by a separator is an unambiguous
    /// total-film clock. Later action timing and dialogue cannot override it.
    /// Keep the legacy free-form estimate for briefs without this header.
    static func declaredStorySeconds(_ brief: String) throws -> Int? {
        guard !ShotTiming.claims(brief), let body = storyBody(brief) else { return nil }
        let pattern = #"^([+＋\-－]?[0-9０-９]+(?:[.．][0-9０-９]+)?|[零一二两三四五六七八九十百千万]+)\s*(?:秒(?:钟)?|seconds?\b|s\b)\s*(?=[，,。；;：:\n]|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let range = Range(match.range(at: 1), in: body) else { return nil }
        let token = String(body[range]).applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? String(body[range])
        let problem = DirectionFailure("剧情成片的总片长须为 6–60 整秒；不能自动截短或延长。请改用明确片长，或将长片分场制作。")
        let value: Int
        if let number = Int(token) {
            value = number
        } else {
            let digits = Array("零一二三四五六七八九")
            let fields = token.replacingOccurrences(of: "两", with: "二").components(separatedBy: "十")
            func digit(_ s: String, empty: Int) -> Int? {
                if s.isEmpty { return empty }
                guard s.count == 1, let first = s.first else { return nil }
                return digits.firstIndex(of: first)
            }
            if fields.count == 2, let tens = digit(fields[0], empty: 1),
               let units = digit(fields[1], empty: 0), tens > 0 {
                value = tens * 10 + units
            } else if fields.count == 1, let n = digit(fields[0], empty: 0) {
                value = n
            } else { throw problem }
        }
        guard storySeconds.contains(value) else { throw problem }
        return value
    }

    static func checkedLength(_ request: DirectorRequest) throws -> Int {
        if let timing = try ShotTiming.parse(request.brief) { return timing.total }
        if let declared = try declaredStorySeconds(request.brief) { return declared }
        return length(request)
    }

    static func length(_ request: DirectorRequest) -> Int {
        if let timing = try? ShotTiming.parse(request.brief) { return timing.total }
        if let declared = try? declaredStorySeconds(request.brief) { return declared }
        let text = routingBrief(request.brief).lowercased()
        let isStory = storyBody(request.brief) != nil
        let maximum = isStory ? storySeconds.upperBound : 30
        // In a paragraph only a declared leading total or exact shot schedule
        // owns the master clock. A duration within an action is not a film length.
        if !isStory, let range = text.range(of: #"[零一二两三四五六七八九十]{1,3}(?=\s*秒)"#, options: .regularExpression) {
            let value = String(text[range]).replacingOccurrences(of:"两",with:"二")
            let digits = Array("零一二三四五六七八九")
            let fields = value.components(separatedBy:"十")
            func digit(_ part:String, empty:Int) -> Int? {
                if part.isEmpty { return empty }
                guard part.count == 1, let first = part.first else { return nil }
                return digits.firstIndex(of:first)
            }
            if fields.count == 2, let a = digit(fields[0],empty:1), let b = digit(fields[1],empty:0) {
                return min(maximum,max(6,10*a+b))
            }
            if let n = digit(value,empty:0) { return max(6,n) }
        }
        var fallback = request.seconds
        if isStory {
            if let plan = try? VoicePlan.parse(request.brief) {
                // Reserve time for establishing shots and longer lines. Only use
                // this estimate in the absence of an explicit duration.
                let silent = max(3,plan.beatCount) - plan.cues.count
                let spoken = plan.cues.reduce(0) { $0 + max(2,($1.text.count+3)/4+1) }
                fallback = max(fallback,2*silent + spoken)
            }
            return min(maximum,max(6,fallback))
        }
        return min(maximum,max(6,DirectorRequest.length(text,fallback:fallback,maximum:maximum)))
    }

    /// Inspect only the visual/control brief when dispatching a film. A line an
    /// actor speaks must not be mistaken for an editor command or an export flag.
    static func routingBrief(_ text: String) -> String {
        guard text.utf8.count <= 4800 else { return text }
        if let plan = try? VoicePlan.parse(text) { return plan.story }
        // A malformed schedule still belongs to the film route for a useful,
        // local error; do not forward the bad quoted clauses to another planner.
        if let index = VoicePlan.voiceStart(text) { return String(text[..<index]) }
        return text
    }

    static func hasVoiceRequest(_ text: String) -> Bool {
        text.utf8.count <= 4800 && (storyBody(text) != nil || VoicePlan.voiceStart(text) != nil)
    }

    /// A line in unstructured prose or an edited shot is not necessarily
    /// a valid VoicePlan field. Never treat a leftover speech marker as art
    /// direction, nor infer an actor, payment or export from it.
    static func unparsedSpeech(_ visual: String) -> Bool {
        visual.range(of:#"(?:说道|回答|说|问|答|喊|台词|对白|旁白|配音|\b(?:says?|asks?|replies|dialogue|narration|voiceover|tts)\b)\s*(?:[:：]|[“「『"‘])"#,
                     options:[.regularExpression,.caseInsensitive]) != nil
    }

    /// The shot-only editor cannot dub. Malformed speech also belongs on
    /// the production preflight path, never in a best-effort visual request.
    static func needsSpeechPreview(_ text: String) -> Bool {
        guard text.utf8.count <= 4800 else { return true }
        guard let voice = try? VoicePlan.parse(text) else { return true }
        return voice.line != nil || !voice.cues.isEmpty || voice.miMo || unparsedSpeech(voice.story)
    }

    /// A scenic request does not need a model inventing an actor. The storyboard
    /// schema intentionally requires a cast for character-driven films.
    static func requestsEmptyStage(_ brief:String) -> Bool {
        let text = brief.lowercased()
        return ["空镜","无人风景","不要角色","不要人物","仅镜头","只推镜头","只做运镜","无人物","不加人物",
                "no characters","no people","camera only","pan only"].contains(where:text.contains)
    }

    static func muted(_ brief:String) -> Bool {
        let s = brief.lowercased()
        return ["无声","静音","不要声音","没有声音","silent film","without audio","no sound"].contains(where:s.contains)
    }

    static func music(_ brief:String) -> Bool {
        !muted(brief) && !["不要配乐","不要背景音乐","不要音乐","不用配乐","不需要音乐","不需要配乐",
                            "不加配乐","不加音乐","不加背景音乐","无配乐","无背景音乐",
                            "no music","without music","no background music","without background music"].contains(where:brief.lowercased().contains)
    }

    /// Parse before the first planner request. Only this explicit user field can
    /// request speech. Never use a role name or a model reply as a paid directive.
    /// Keeping the spoken line out of the visual brief also prevents "30 秒"/
    /// "静音"/character names inside dialogue from changing the film.
    struct VoicePlan {
        var story: String
        var line: String?
        var miMo = false
        var lead = false

        struct Cue {
            let startFrame: Int
            let actor: String?
            let text: String
            // Preserve the whole unquoted subject until the actual cast is
            // known. Never trim a suffix from an arbitrary proper name.
            var subject: String? = nil
            var acting: String = ""
            // Optional shot lock for explicit paragraph dialogue only.
            // Timed takes and off-camera narration may continue across cuts.
            var shotEnd: Int? = nil
        }
        struct Slot {
            let frames: Range<Int>
            let actor: String?
            let text: String
            var acting: String = ""
        }
        var cues: [Cue] = []

        /// Sequential, local voice cues. Keep the exact words and their role
        /// mapping on-device; the visual planner sees only the story prefix.
        private static let separators = CharacterSet(charactersIn:"，,。；;").union(.whitespacesAndNewlines)
        private static let entry = #"第?\s*([+－-]?[0-9０-９]+(?:[.．][0-9０-９]+)?)\s*(?:秒|seconds?\b|s\b)\s*(?:(旁白)|([\p{L}\p{N}_ ·-]{1,24}?)\s*台词)\s*[:：]\s*"#
        private static let quoted = #"「[^」]*」|『[^』]*』|“[^”]*”|"[^"]*""#
        private static let firstEntry = try? NSRegularExpression(
            pattern:quoted + #"|(?:^|[，,。；;\n])\s*"# + entry,
            options:[.caseInsensitive])
        private static let nextEntry = try? NSRegularExpression(pattern:"^" + entry,options:[.caseInsensitive])
        private static let close: [Character:Character] = ["「":"」", "『":"』", "“":"”", "\"":"\""]
        private static let cueExample = DirectionFailure("请在故事末尾按时间写 1–6 句带引号的本机台词，例如：0.5秒 小狐狸台词：“走吧”；3秒 小兔台词：“等等我”。")

        static func voiceStart(_ text: String) -> String.Index? {
            timedStart(text)?.lowerBound ?? fields(text).first
                .flatMap { Range($0.range,in:text)?.lowerBound }
        }

        private static func timedStart(_ text: String) -> Range<String.Index>? {
            firstEntry?.matches(in:text,range:NSRange(text.startIndex...,in:text))
                .first(where:{ $0.range(at:1).location != NSNotFound })
                .flatMap { Range($0.range,in:text) }
        }

        private static func timed(_ text: String, first: Range<String.Index>) throws -> Self {
            let prefix = String(text[..<first.lowerBound]).trimmingCharacters(in:separators)
            let (story, cloud) = try multiProvider(prefix, paragraph:false)
            guard !story.isEmpty else { throw cueExample }
            guard !FilmAgentStory.muted(story) else {
                throw DirectionFailure("静音和配音不能同时使用，请移除其中一个。")
            }
            // Find only real headers outside quotation pairs. No un-timed
            // speech field may be mixed into the visual prefix.
            guard fields(story).isEmpty else { throw cueExample }
            var cues: [Cue] = []
            var remaining = String(text[first.lowerBound...]).trimmingCharacters(in:separators)
            while !remaining.isEmpty {
                guard cues.count < 6,
                      let match = nextEntry?.firstMatch(in:remaining,range:NSRange(remaining.startIndex...,in:remaining)),
                      let time = Range(match.range(at:1),in:remaining),
                      let header = Range(match.range,in:remaining),
                      let start = Double(remaining[time]), (0..<30).contains(start) else { throw cueExample }
                let who = Range(match.range(at:3),in:remaining)
                    .map { String(remaining[$0]).trimmingCharacters(in:.whitespaces) }
                guard who != "", who?.range(of:"^" + provider + "$",options:[.regularExpression,.caseInsensitive]) == nil else {
                    throw cueExample
                }
                let tail = remaining[header.upperBound...]
                guard let quote = tail.first, let endChar = close[quote],
                      let end = tail.dropFirst().firstIndex(of:endChar) else { throw cueExample }
                let line = tail[tail.index(after:tail.startIndex)..<end].trimmingCharacters(in:.whitespacesAndNewlines)
                try checkLine(line)
                cues.append(.init(startFrame:Int((start*24).rounded()),actor:who,text:line))
                let rest = tail[tail.index(after:end)...].drop(while:{ $0 == " " || $0 == "\t" })
                if let token = rest.first,
                   token != "\r\n" && !"，,。；;\r\n".contains(token) { throw cueExample }
                remaining = rest.trimmingCharacters(in:separators)
            }
            return .init(story:story,miMo:cloud,cues:cues)
        }

        func slots(seconds: Int) throws -> [Slot] {
            let last = seconds * 24
            return try cues.enumerated().map { i,cue in
                let next = i + 1 == cues.count ? last : cues[i+1].startFrame
                let end = min(cue.shotEnd ?? next,next)
                guard cue.startFrame < last, end <= last, end-cue.startFrame >= 12 else {
                    throw DirectionFailure("第 \(i+1) 句超出片长或与下一句重叠。请按时间顺序为每句留至少 0.5 秒。")
                }
                let stop = speakingBeats.isEmpty ? end : min(end,cue.startFrame+30*24)
                return .init(frames:cue.startFrame..<stop,actor:cue.actor,text:cue.text,acting:cue.acting)
            }
        }

        private static let aliases: [Set<String>] = [["小狐狸","狐狸","小狐","fox"],["小兔","兔子","兔","rabbit","bunny"],
            ["小猫","猫咪","猫","cat","kitten"],["机器人","小机器人","robot"]]

        private static func normalized(_ name: String) -> String {
            name.filter { !$0.isWhitespace }.precomposedStringWithCanonicalMapping.lowercased()
        }

        /// Match exact cast names (spacing-insensitive) first. Use only the
        /// four known aliases, never guessed substring identity on user art.
        static func actorIndex(_ who: String, in cast: [DirectorBoard.Role]) throws -> Int {
            let wanted = normalized(who)
            guard !cast.isEmpty else { throw DirectionFailure("没有可说台词的角色。无人镜头请使用「0秒 旁白：…」。") }
            if wanted == "主角" { return 0 }
            var matches = cast.indices.filter { normalized(cast[$0].name) == wanted }
            if matches.isEmpty {
                if let names = aliases.first(where:{ $0.contains(wanted) }) {
                    matches = cast.indices.filter { names.contains(normalized(cast[$0].name)) }
                }
            }
            guard matches.count == 1, let index = matches.first else {
                throw DirectionFailure("台词角色未在分镜中找到或重名。请在故事中列出每位演员，并使用同样的角色名。")
            }
            return index
        }

        private static func checkLine(_ line: String) throws {
            guard !line.isEmpty, line.count <= 110, line.utf8.count <= 660,
                  line.rangeOfCharacter(from:.controlCharacters) == nil,
                  line.range(of:#"[\u202A-\u202E\u2066-\u2069]"#,options:.regularExpression) == nil else {
                throw DirectionFailure("请写 1–110 字的单行台词，不含控制字符。")
            }
        }

        private static let provider = #"(?:小米\s*(?:mimo)?|(?<![a-z])(?:xiaomi\s+)?mimo(?![a-z]))"#
        // A whole, unquoted clause is the only multi-line opt-in, never
        // an actor name, a word inside a line, or a planner-provided field.
        private static let multiSelector = #"(?:请\s*)?(?:(?:使用|采用|用)\s*)?小米(?:\s*MiMo)?\s*配音"#
        private static let requestVocabulary = #"(?:使用|启用|改用|采用|用|\bwith\s+|\buse\s+)"# + provider +
            #"|"# + provider + #"\s*(?:的\s*)?(?:配音|旁白|TTS|语音合成|narration|voiceover)|云端配音|云端旁白"#

        private static func multiProvider(_ raw:String, paragraph:Bool) throws -> (String,Bool) {
            let options: String.CompareOptions = [.regularExpression,.caseInsensitive]
            let delimiter = #"[，,。；;\r\n]"#
            let selector = paragraph
                ? #"^\s*(?:[0-9零一二两三四五六七八九十]{1,3}\s*秒\s*"# + delimiter + #"\s*)?"# + multiSelector + #"\s*"# + delimiter
                : delimiter + #"\s*"# + multiSelector + #"\s*$"#
            var story = raw
            var cloud = false
            if let range = raw.range(of:selector,options:options),
               let phrase = raw[range].range(of:multiSelector,options:options) {
                // Keep duration and neighbouring shot separators intact.
                var removal = phrase
                if paragraph { removal = phrase.lowerBound..<range.upperBound }
                else { removal = range }
                story.removeSubrange(removal)
                story = story.trimmingCharacters(in:separators)
                cloud = true
            }
            let visible = story.replacingOccurrences(of:quoted,with:" ",options:.regularExpression)
            guard visible.range(of:requestVocabulary,options:options) == nil else {
                throw DirectionFailure("多人小米配音请单独写「用小米 MiMo 配音」：放在剧情开头，或紧接第一句定时台词前。未发送。")
            }
            if cloud, visible.range(of:#"(?:本机|本地|系统)\s*(?:配音|对白|旁白|朗读)|(?:不用|不要|不使用|禁止|别用|取消|禁用)\s*小米|不要配音|不加配音|关闭配音"#,
                                    options:options) != nil {
                throw DirectionFailure("小米与本机配音要求冲突，未发送。请只选一种。")
            }
            return (story,cloud)
        }

        private static let cue = #"(主角台词|主角说|台词|旁白|配音|narration|voiceover|dialogue|tts)\s*[:：]\s*"#
        private static let speech = try? NSRegularExpression(pattern:quoted + "|" + cue,options:[.caseInsensitive])
        private static func fields(_ text: String) -> [NSTextCheckingResult] {
            speech?.matches(in:text,range:NSRange(text.startIndex...,in:text))
                .filter { $0.range(at:1).location != NSNotFound } ?? []
        }

        // Only the user's paragraph can supply dialogue. Remove the words before
        // duration, permission, cast, cloud planning and task-history decisions.
        var speakingBeats: [Int] = []
        var beatCount = 0
        /// Keep acting directions in the visual beat, never in the actor ID.
        /// Match complete stock aliases, not arbitrary names containing 猫/兔.
        private static let actingSuffix = #"(?:(?:挥手|点头|摇头|鞠躬|眨眼|闭眼|睁眼|抬眼|垂眼|微笑|笑|轻声|低声|大声|喊|惊讶|惊喜|吃惊|开心|难过|伤心|担心|皱眉|生气)(?:着|地)?){1,4}$"#
        private static func paragraphSpeaker(_ speaker:String, previous:String) throws -> String {
            guard let direction = speaker.range(of:actingSuffix,options:.regularExpression) else { return speaker }
            let name = String(speaker[..<direction.lowerBound])
            if !name.isEmpty {
                // Preserve a preceding walk/turn in e.g. 小兔跑来挥手说;
                // never silently collapse an unknown proper name to a stock role.
                let subject = name.replacingOccurrences(of:#"(?:(?:向左|向右|往左|往右|朝左|朝右|向前|走来|跑来|走过来|跑过来|回头|转身|轻轻|慢慢|突然|又)){1,3}$"#,
                                                        with:"",options:.regularExpression)
                if subject == "主角" { return subject }
                guard aliases.contains(where:{ $0.contains(subject.lowercased()) }) else { return speaker }
                return subject
            }
            let beat = FilmAgentStory.storyBeats(previous).last ?? ""
            let clauses = beat.components(separatedBy:CharacterSet(charactersIn:"，,、"))
            for clause in clauses.reversed() {
                let actors = FilmAgentStory.cast(clause)
                if actors.count == 1 { return actors[0] }
                if actors.count > 1 {
                    if actors.count == 2, FilmAgentStory.gazeRecipient(clause,names:actors) == 1 { return actors[0] }
                    break
                }
            }
            throw DirectionFailure("请在对白前写明说话角色。")
        }

        /// A full credited name (including a name such as 阿笑) wins over
        /// any reading as an acting cue. For free-form roles accept only a
        /// complete cast name + explicit 地/着 direction, never a word found
        /// inside the dialogue, the provider's shot description or design.
        private static func delivery(_ cue:Cue, cast:[DirectorBoard.Role]) throws -> (actor:String?,acting:String) {
            guard let who = cue.actor, let subject = cue.subject else { return (cue.actor,"") }
            let raw = normalized(subject)
            let names = cast.map { normalized($0.name) }
            if names.contains(raw) {
                _ = try actorIndex(subject,in:cast)
                return (subject,"")
            }
            let options = names.enumerated().compactMap { (index,name) -> (Int,String)? in
                guard !name.isEmpty, raw.hasPrefix(name) else { return nil }
                let suffix = String(raw.dropFirst(name.count))
                guard suffix.contains("地") || suffix.contains("着"),
                      suffix.range(of:"^" + actingSuffix,options:.regularExpression) != nil else { return nil }
                return (index,suffix)
            }
            guard options.count <= 1 else {
                throw DirectionFailure("台词角色与表演提示有歧义，请分开写明角色和动作。")
            }
            if let (i,acting) = options.first { return (cast[i].name,acting) }
            // Retain the stock alias / explicit 主角 resolution already
            // established by the paragraph parser. Unknown names still fail.
            let acting = who != subject ? subject.range(of:actingSuffix,options:.regularExpression).map { String(subject[$0]) } : nil
            return (who,acting ?? "")
        }

        static func paragraph(_ rawBody:String) throws -> Self {
            let (story, cloud) = try multiProvider(rawBody,paragraph:true)
            // A closing quote can end a beat. Insert a separator *after*
            // complete quoted tokens, never inside the precise spoken text.
            let quotes = try NSRegularExpression(pattern:quoted)
            let endings = quotes.matches(in:story,range:NSRange(story.startIndex...,in:story)).compactMap { match in
                Range(match.range,in:story)?.upperBound
            }
            var body = "", previous = story.startIndex
            for end in endings {
                body += story[previous..<end]
                if let next = story[end...].first(where:{ !$0.isWhitespace }), !"，,。；;！!？?".contains(next) {
                    body.append("。")
                }
                previous = end
            }
            body += story[previous...]
            guard !body.isEmpty, body.utf8.count <= 4800 else { throw cueExample }
            let pattern = #"(^|[，,。；;！!？?\n])\s*(?:【[^】\n\r]{1,36}】\s*)?([\p{L}\p{N}_·]{1,22}?)(?:说道|回答|说|问|答|喊)\s*[:：]?\s*(“[^”]*”|「[^」]*」|『[^』]*』|"[^"]*")"#
            let regex = try NSRegularExpression(pattern:pattern)
            let matches = regex.matches(in:body,range:NSRange(body.startIndex...,in:body))
            guard matches.count <= 12 else { throw DirectionFailure("剧情成片每片最多 12 句对白。") }
            var visual = "", cursor = body.startIndex
            var lines:[Cue] = [], indices:[Int] = []
            for match in matches {
                guard let full = Range(match.range,in:body), let who = Range(match.range(at:2),in:body),
                      let words = Range(match.range(at:3),in:body) else { throw cueExample }
                let speaker = String(body[who])
                let role = try paragraphSpeaker(speaker,previous:visual+String(body[cursor..<who.lowerBound]))
                let line = body[words].dropFirst().dropLast().trimmingCharacters(in:.whitespacesAndNewlines)
                try checkLine(line)
                visual += body[cursor..<who.upperBound] + "开口"
                let index = FilmAgentStory.storyBeats(visual).count-1
                guard indices.last != index else { throw DirectionFailure("请用句号分开每位角色的对白，每镜一句。") }
                indices.append(index)
                lines.append(.init(startFrame:0,actor:role == "旁白" ? nil : role,text:line,subject:speaker))
                cursor = full.upperBound
            }
            visual += body[cursor...]
            guard !visual.contains(where:{ "“”「」『』\"".contains($0) }),
                  fields(visual).isEmpty, timedStart(visual) == nil,
                  visual.range(of:provider,options:[.regularExpression,.caseInsensitive]) == nil,
                  !visual.contains("云端配音") else {
                throw DirectionFailure("请将每句对白写成「小兔说：“出发！”」并用句号分镜。小米配音请使用独立的开头选项。")
            }
            guard !cloud || !lines.isEmpty else { throw DirectionFailure("小米配音需要至少一句带引号的台词，未发送。") }
            guard lines.isEmpty || !FilmAgentStory.muted(visual) else { throw DirectionFailure("静音和对白不能同时使用。") }
            let count = FilmAgentStory.storyBeats(visual).count
            guard count > 0, count <= FilmAgentStory.storyShots.upperBound else { throw DirectionFailure("剧情成片支持 1–24 镜，请将长故事分场制作。") }
            return .init(story:"剧情成片：" + visual,miMo:cloud,cues:lines,speakingBeats:indices,beatCount:count)
        }

        /// Keep dialogue timing on the device, including when a cloud
        /// director provides the visuals. Never pass the lines to a planner.
        func paced(_ source:DirectorBoard) -> DirectorBoard {
            guard !speakingBeats.isEmpty, speakingBeats.count == cues.count else { return source }
            var board = source
            for (i,beat) in speakingBeats.enumerated() {
                let index = FilmAgentStory.authoredShotIndex(beat,count:beatCount)
                guard board.shots.indices.contains(index) else { return source }
                board.shots[index].weight = min(8,max(4,(cues[i].text.count+3)/4+2))
            }
            return board
        }

        func scheduled(for board:DirectorBoard, seconds:Int) throws -> Self {
            try board.validateClock(seconds)
            let edits = try FilmDialogueOverlap.edits(self,board:board,seconds:seconds)
            guard !speakingBeats.isEmpty else { return self }
            let cuts = board.cuts(seconds)
            guard cuts.count == max(3,beatCount), cues.count == speakingBeats.count else {
                throw DirectionFailure("镜头数量与对白不一致，请按句号分镜。")
            }
            var result = self
            // Preserve intentional L-cuts by default. The control brief has
            // already had all spoken words removed.
            let lockDialogue = story.contains("对白不跨镜") || story.contains("台词不跨镜")
            for (i,index) in speakingBeats.enumerated() {
                let shot = FilmAgentStory.authoredShotIndex(index,count:beatCount)
                guard cuts.indices.contains(shot) else { throw Self.cueExample }
                let cue = cues[i]
                let mark = try Self.delivery(cue,cast:board.cast)
                if let edit = edits[i] {
                    guard let actor = mark.actor, try Self.actorIndex(actor,in:board.cast) != edit.listener else {
                        throw DirectionFailure("跨镜对白需要具名说话者，相邻镜头的听者不能是同一个角色。")
                    }
                }
                result.cues[i] = Cue(startFrame:edits[i]?.window.lowerBound ?? cuts[shot].lowerBound,actor:mark.actor,text:cue.text,
                                     subject:cue.subject,acting:mark.acting,
                                     shotEnd:edits[i]?.window.upperBound ?? (lockDialogue && mark.actor != nil ? cuts[shot].upperBound : nil))
            }
            return result
        }

        static func parse(_ text: String) throws -> Self {
            if let timing = try FilmAgentStory.ShotTiming.parse(text) {
                guard let body = FilmAgentStory.storyBody(text) else { throw cueExample }
                let plan = try paragraph(body)
                guard plan.beatCount == timing.frames.count else {
                    throw DirectionFailure("逐镜时长必须与剧情句数一一对应（至少三句），不会补镜或调整时长。")
                }
                return plan
            }
            if let body = FilmAgentStory.storyBody(text) { return try paragraph(body) }
            if let start = timedStart(text) { return try timed(text,first:start) }
            let example = DirectionFailure("请只写一句带引号的台词，例如「小米旁白：“一路有光。”」或「主角台词：“出发！”」。")
            let hits = fields(text)
            let explicit = provider + #"\s*(?:的\s*)?(?:配音|旁白|主角|台词|tts|narration|dialogue|voiceover)"#
            guard let field = hits.first, let label = Range(field.range(at:1),in:text),
                  let tag = Range(field.range,in:text) else {
                if text.range(of:explicit,options:[.regularExpression,.caseInsensitive]) != nil ||
                    text.range(of:#"(?<![a-z])mimo(?![a-z])"#,options:[.regularExpression,.caseInsensitive]) != nil {
                    throw example
                }
                return .init(story:text)
            }
            guard hits.count == 1 else { throw example }
            let tail = text[tag.upperBound...]
            guard let first = tail.first else { throw example }
            let line: String, next: String.Index
            if let closing = close[first] {
                let rest = tail.dropFirst()
                guard let end = rest.firstIndex(of:closing) else { throw example }
                line = rest[..<end].trimmingCharacters(in:.whitespacesAndNewlines)
                next = text.index(after:end)
            } else {
                next = tail.firstIndex(where:{ "\n；;".contains($0) }) ?? text.endIndex
                line = tail[..<next].trimmingCharacters(in:.whitespacesAndNewlines)
            }
            let before = String(text[..<tag.lowerBound])
            let after = String(text[next...])
            let withoutLine = before + " " + after
            // A mention inside the spoken line is not a choice of provider.
            // Require adjacency or a standalone request (e.g. 用小米配音，主角台词：…).
            let selector = #"(?:请\s*)?(?:使用|启用|改用|采用|用|with\s+|use\s+)?"# + provider +
                #"(?:\s*的)?(?:\s*(?:配音|旁白|语音合成|TTS|narration|voiceover))?"#
            let options: String.CompareOptions = [.regularExpression,.caseInsensitive]
            let marked = before.range(of:selector + #"\s*$"#,options:options) != nil ||
                withoutLine.range(of:explicit,options:options) != nil ||
                withoutLine.range(of:#"(?:使用|启用|改用|采用|用|with\s+|use\s+)"# + provider,options:options) != nil
            guard before.range(of:#"(?:不要|不用|别|不加|取消|不要加|without|no)\s*(?:系统|本机|本地)?\s*$"#,
                               options:options) == nil else { throw example }
            let role = text[label].lowercased()
            if role == "台词" {
                let qualifier = String(before.split(omittingEmptySubsequences:false,whereSeparator:{"，,。；;\r\n".contains($0)}).last ?? "")
                    .trimmingCharacters(in:.whitespaces)
                if !qualifier.isEmpty, qualifier.range(of:"^" + selector + "$",options:options) == nil,
                   qualifier.range(of:#"^[\p{L}\p{N}_ ·.\-]{1,24}$"#,options:.regularExpression) != nil {
                    // A typed name is explicit. Never silently assign that
                    // line to actor 1 simply because it ends in "台词".
                    throw cueExample
                }
            }
            let lead = ["主角说","主角台词","台词","dialogue"].contains(role)
            if marked {
                guard close[first] != nil else { throw example }
                let negated = #"(?:不|别|禁止|无需|拒绝|禁用|取消|不要|without\b|not\b|no\b)[^，,。；;\n]{0,10}"# + provider
                guard withoutLine.range(of:negated,options:options) == nil,
                      withoutLine.range(of:#"(?:本机|系统|本地|device|system)\s*(?:语音|配音|旁白|tts)?\s*(?:$|[,，。；;])"#,options:options) == nil else {
                    throw DirectionFailure("配音服务要求冲突，未发送请求。请选本机旁白或小米配音。")
                }
            } else if role == "tts" || withoutLine.range(of:#"(?<![a-z])mimo(?![a-z])|云端配音|云端旁白"#,options:options) != nil {
                throw example
            }
            let story = (marked ? withoutLine.replacingOccurrences(of:selector,with:" ",options:options) : withoutLine)
                .trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"，,。；;")))
            try checkLine(line)
            guard !FilmAgentStory.muted(story) else {
                throw DirectionFailure("静音和配音不能同时使用，请移除其中一个。")
            }
            return .init(story:story,line:line,miMo:marked,lead:lead)
        }
    }

    static func requiresOffline(_ brief:String) -> Bool {
        (brief.contains("行走接切") && FilmWalkMatch.hasRequest(routingBrief(brief))) ||
            DirectorRequest.requestsLocalOnly(brief)
    }

    /// Narration is off-camera. Only explicit lead dialogue asks for a mouth;
    /// reject an ambiguous or unsupported rig before asking for paid synthesis.
    static func prepareSpeaker(_ name:String?, localLead:Bool, device:Bool,
                               drawnMouths:[[VectorShape]]?, actorIndex:Int = 0, atFrame:Int = 0,
                               in p:inout Project) throws -> UUID {
        let unavailable = DirectionFailure("\(name ?? "主角")没有可用的口型切换层。请换用带 mouth 标记的角色，或把台词写为旁白。")
        guard let name else { throw unavailable }
        let actor = p.layers.firstIndex { $0.kind == .group && $0.name == name && $0.parentID == nil && $0.order == 30+actorIndex*50 }
        let builtIn = localLead && ["机器人","小狐狸","小兔","小猫"].contains(name)
        if builtIn || drawnMouths != nil {
            guard let actor, let i = p.layers.firstIndex(where:{ $0.parentID == p.layers[actor].id &&
                $0.kind == .vector && $0.name == name + " · 头" }),
                let slot = p.layers[actor].childIDs.firstIndex(of:p.layers[i].id) else { throw unavailable }
            var head = p.layers[i]
            var mouths: [[VectorShape]]
            if let drawnMouths {
                mouths = drawnMouths
            } else if name == "机器人" {
                mouths = [1.5,3.0,5.0,7.0].map { height in
                    let path = Shapes.roundedRect(Rect(minX:63,minY:-321-height,maxX:102,maxY:-321+height),radius:height)
                    return [VectorShape(fillHex:"#145366",commands:path),
                            VectorShape(fillHex:"#8DFBE6",commands:Shapes.ellipse(center:Vec2(82,-321),rx:15,ry:height*0.65))]
                }
            } else {
                // Separate the original profile's smile from its cheek so there
                // is no closed-mouth line visible behind the other three poses.
                guard var art = head.art, let smile = art.shapes.last,
                      smile.fillHex.uppercased().hasSuffix("7E3A32") else { throw unavailable }
                art.shapes.removeLast()
                head.art = art
                var openings = [
                    "643032 M83 -332 Q107 -321 131 -346 Q111 -311 83 -332 Z",
                    """
                    462333 M82 -333 Q106 -322 132 -347 Q110 -301 82 -333 Z
                    ED967D M95 -325 Q106 -328 117 -327 Q107 -317 95 -325 Z
                    """,
                    """
                    3A2133 M80 -334 Q105 -324 132 -347 Q111 -295 80 -334 Z
                    FBD7BB M89 -332 Q113 -328 127 -343 Q113 -326 91 -330 Z
                    ED806D M92 -322 Q108 -328 117 -325 Q106 -313 92 -322 Z
                    """
                ].map { DirectorPart("口型",0,0,$0).art }
                if actorIndex != 0 { openings = openings.map { $0.transformed(by:.scale(-1,1)) } }
                mouths = [[smile]] + openings.map(\.shapes)
            }
            if builtIn && name == "机器人" && actorIndex != 0 {
                mouths = mouths.map { VectorArt(shapes:$0).transformed(by:.scale(-1,1)).shapes }
            }
            guard mouths.count == 4, mouths.allSatisfy({ !$0.isEmpty }) else { throw unavailable }
            // Keep one editable transform above the face and switch: user edits
            // to a head turn must carry all four cels, not just today's pose.
            var face = Layer(name:name + " · 面部",kind:.group,parentID:head.parentID,order:head.order,
                             pivot:head.pivot,bounds:head.bounds,tags:[LinkedScene.stackTag],anim:head.anim)
            head.parentID = face.id
            head.anim = .init()
            var mouth = Layer(name:name + " · 口型",kind:.switchLayer,parentID:face.id,order:head.order+1,
                              bounds:VectorArt(shapes:mouths.flatMap { $0 }).bounds,tags:["mouth","face"])
            let labels = ["闭合","微张","开口","大开口"]
            for (j,shapes) in mouths.enumerated() {
                var cel = DirectorStage.vector(name + " · " + labels[j],shapes,mouth.order)
                cel.parentID = mouth.id
                DirectorStage.inheritDrawnHeadBinding(head,into:&cel,in:p)
                mouth.childIDs.append(cel.id)
                p.layers.append(cel)
            }
            face.childIDs = [head.id,mouth.id]
            p.layers[actor].childIDs[slot] = face.id
            p.layers[i] = head
            p.layers.append(contentsOf:[face,mouth])
            return mouth.id
        }
        let members = actor.map { Set(p.descendants(ofLayer:p.layers[$0].id)) } ?? []
        let targets = p.layers.filter { (device || members.contains($0.id)) &&
            $0.kind == .switchLayer && $0.tags.contains("mouth") }
        guard targets.count == 1, let mouth = targets.first, mouth.childIDs.count >= 2,
              mouth.visible, mouth.anim.switchIndex.isDiscrete, !mouth.anim.switchIndex.isMuted else { throw unavailable }
        // Before paid synthesis, verify the authored switch can actually show
        // every required shape. A smart driver or hidden parent may override it.
        guard let i = p.layers.firstIndex(where:{ $0.id == mouth.id }) else { throw unavailable }
        var probe = p
        let time = p.frameClock.seconds(atFrame)
        for (n,id) in mouth.childIDs.prefix(4).enumerated() {
            try Task.checkCancellation()
            probe.layers[i].anim.switchIndex.keys = [Keyframe(time:time,value:Double(n),easing:.linear)]
            let pose = Pose(project:probe,time:time)
            guard let active = pose.activeSwitchChild(mouth), active.id == id, pose.isVisible(active) else {
                throw unavailable
            }
        }
        return mouth.id
    }

    /// Build a separate puckered exposure only on our own fresh vector rigs.
    /// Squeeze the open cel towards its centre, including all authored mood
    /// keys. Do not replace any of the four drawings or animate the listener.
    static func exposures(_ levels:[Int],target:UUID,generated:Bool,in p:inout Project) throws -> [Int] {
        guard levels.contains(4) else { return levels }
        let small = levels.map { $0 == 4 ? 1 : $0 }
        guard generated, let i = p.layerIndex(target), p.layers[i].kind == .switchLayer,
              p.layers[i].tags.contains("mouth") else { return small }
        let ids = p.layers[i].childIDs
        if ids.count == 5, p.layer(ids[4])?.tags.contains("film-rounded-vowel") == true { return levels }
        guard ids.count == 4, let open = p.layer(ids[2]), open.parentID == target,
              let base = open.art, !open.bounds.isEmpty else { return small }
        let centre = open.bounds.center
        let squeeze = AffineTransform(a:0.45,b:0,c:0,d:1,tx:0.55*centre.x,ty:0)
        let shaped = base.transformed(by:squeeze)
        var cel = DirectorStage.vector(p.layers[i].name+" · 圆唇",shaped.shapes,open.order)
        cel.parentID = target
        cel.tags = ["film-rounded-vowel"]
        if let mood = open.pointAnimation {
            var track = VectorPointAnimation(art:shaped)
            for key in mood.keys {
                let points = key.positions.map { squeeze.apply($0) }
                guard key.hold, let pose = shaped.replacingPositions(points) else { return small }
                track.keys.append(VectorPointKey(time:key.time,positions:points,easing:key.easing,hold:true))
                cel.bounds = cel.bounds.union(pose.bounds)
            }
            try track.validate(for:shaped)
            cel.pointAnimation = track
            cel.tags.append("film-mouth-expression")
        }
        p.layers[i].childIDs.append(cel.id)
        p.layers.append(cel)
        return levels
    }

    static func applySpeech(_ levels:[Int], target:UUID, startFrame:Int = 0,
                            active:Range<Int>? = nil, to p:inout Project) throws {
        let clock = p.frameClock
        // A marked hum can be audible with a closed mouth for its entire
        // duration. Only verified timing, never a silent energy take, allows it.
        if let active, active.isEmpty || active.lowerBound < 0 || active.upperBound > levels.count {
            throw DirectionFailure("口型标记超出当前声音片段。")
        }
        guard let first = levels.firstIndex(where:{ $0 > 0 }) ?? active?.first,
              let last = levels.lastIndex(where:{ $0 > 0 }) ?? active?.last else {
            throw DirectionFailure("人声过轻，无法生成口型。")
        }
        // Preserve every imported key outside the actual take. End with a
        // closed frame if space allows, then restore the pre-existing pose.
        let start = max(0,min(first,active?.lowerBound ?? first)-1)
        let end = min(levels.count,max(last+1,active?.upperBound ?? last+1)+1)
        guard MouthTrack.apply(levels:Array(levels[start..<end]),clock:clock,to:&p,offset:clock.seconds(startFrame+start),
                               overlay:true,targetID:target),
              let mouth = p.layer(target) else { throw DirectionFailure("主角口型轨道不可写。") }
        // An existing smart-bone or hidden branch may override a switch.
        let frame = levels.firstIndex(of:3) ?? first
        let pose = Pose(project:p,time:clock.seconds(startFrame+frame))
        guard let selected = pose.activeSwitchChild(mouth), selected.id == mouth.childIDs[min(levels[frame],mouth.childIDs.count-1)],
              pose.isVisible(selected) else { throw DirectionFailure("主角口型不可见或被其他动作覆盖。") }
    }

    struct Phonation {
        let target: UUID
        let frame: Int
        let levels: [Int]
        var active: Range<Int>? = nil
    }

    // Eliminate the constant centre offset d from lower(r) <= d <= upper(r).
    // Each bound is affine in reciprocal zoom r. Every lower/upper pair
    // imposes one linear inequality on r, so the projection is an interval,
    // including potentially narrow solutions missed by a discrete zoom grid.
    struct AffineLensBound {
        let intercept:Double
        let slope:Double
    }
    static func lensExpansionRange(lower:[AffineLensBound],upper:[AffineLensBound],
                                   maximum:Double) throws -> ClosedRange<Double>? {
        guard maximum.isFinite,maximum >= 1,!lower.isEmpty,!upper.isEmpty,
              lower.allSatisfy({ $0.intercept.isFinite && $0.slope.isFinite }),
              upper.allSatisfy({ $0.intercept.isFinite && $0.slope.isFinite }) else { return nil }
        // Parallel inequalities can be consolidated without changing the
        // feasible set; repeated mouths at the same frame share slopes.
        var lows = [Double:Double](), highs = [Double:Double]()
        for b in lower { lows[b.slope] = max(lows[b.slope] ?? -.infinity,b.intercept) }
        for b in upper { highs[b.slope] = min(highs[b.slope] ?? .infinity,b.intercept) }
        // At most two signed slopes per native frame, plus a fixed axis.
        guard lows.count <= 2881,highs.count <= 2881 else { return nil }
        var lo = 1.0,hi = maximum
        for (a,b) in lows {
            try Task.checkCancellation()
            for (c,d) in highs {
                let slope = a-c,limit = d-b
                guard slope.isFinite,limit.isFinite else { return nil }
                if slope == 0 {
                    if limit < 0 { return nil }
                } else {
                    let edge = limit/slope
                    if slope > 0 { hi = min(hi,edge) }
                    else { lo = max(lo,edge) }
                    if lo > hi { return nil }
                }
            }
        }
        return lo...hi
    }

    // Final independent audit of the candidate, including outgoing
    // inter-frame samples at cuts. Only the three flat camera tracks may
    // change; protected key IDs, labels, easing and track metadata survive.
    static func validateSpeechCameraRepair(original:Project,candidate:Project,cuts:[Int],
                                           repaired:Set<Int>) throws {
        let failure = DirectionFailure("对白返修改变了受保护镜头或使摄影机超出画布。")
        let clock = original.frameClock,w = original.canvasWidth/2,h = original.canvasHeight/2
        guard let total = clock.count(seconds:original.duration),total > 0,total <= 1440,
              (2...25).contains(cuts.count),cuts.first == 0,cuts.last == total,
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
              !repaired.isEmpty,repaired.allSatisfy({ (0..<(cuts.count-1)).contains($0) }),
              w.isFinite,h.isFinite,w > 0,h > 0 else { throw failure }
        var permitted = original
        permitted.camera.x = candidate.camera.x
        permitted.camera.y = candidate.camera.y
        permitted.camera.zoom = candidate.camera.zoom
        guard permitted == candidate,original.camera.useTrackCenter,
              original.camera.multiplane == nil,original.camera.smartChannels == nil,
              original.camera.subjectCues == nil else { throw failure }
        let shots = zip(cuts,cuts.dropFirst()).map { $0..<$1 }
        let spans = repaired.sorted().map { clock.seconds(shots[$0].lowerBound)...clock.seconds(shots[$0].upperBound-1) }
        func protected(_ key:Keyframe) -> Bool {
            !spans.contains { $0.contains(key.time) }
        }
        for (before,after) in [(original.camera.x,candidate.camera.x),(original.camera.y,candidate.camera.y),
                               (original.camera.zoom,candidate.camera.zoom)] {
            var allowed = before
            allowed.keys = after.keys
            guard allowed == after,!after.isMuted,!after.isDiscrete,after.modifier == nil,
                  after.keys.allSatisfy({ $0.time.isFinite && $0.value.isFinite && $0.motion == nil }),
                  before.keys.filter(protected) == after.keys.filter(protected) else { throw failure }
        }
        for (shot,frames) in shots.enumerated() {
            for frame in frames {
                try Task.checkCancellation()
                let start = clock.seconds(frame),end = min(original.duration,clock.seconds(frame+1))
                // The cut itself belongs to the next shot. The outgoing
                // interval remains protected even if all integer samples match.
                for fraction in [0.0,0.25,0.5,0.75] {
                    let t = start+(end-start)*fraction
                    let before = [original.camera.x.value(at:t),original.camera.y.value(at:t),original.camera.zoom.value(at:t)]
                    let after = [candidate.camera.x.value(at:t),candidate.camera.y.value(at:t),candidate.camera.zoom.value(at:t)]
                    guard before.allSatisfy(\.isFinite),after.allSatisfy(\.isFinite) else { throw failure }
                    if !repaired.contains(shot) {
                        guard before == after else { throw failure }
                    } else {
                        let x = after[0],y = after[1],z = after[2]
                        guard z >= 1,z <= before[2]+1e-7,
                              x-w/z >= -1e-7,x+w/z <= 2*w+1e-7,
                              y-h/z >= -1e-7,y+h/z <= 2*h+1e-7 else { throw failure }
                    }
                    // Verify actual native camera evaluation at picture frames,
                    // not just authored scalar curves (actions may affect pose).
                    if fraction == 0 {
                        let pose = Pose(project:candidate,time:t)
                        guard pose.depthPlanes == nil,pose.camera.center.x == after[0],
                              pose.camera.center.y == after[1],pose.camera.zoom == after[2] else { throw failure }
                    }
                }
            }
        }
    }

    /// Ensure every speaking frame really selects the intended mouth cel in
    /// that actor's branch. A tight lens may intentionally exclude the other
    /// actor; retain cuts and staging but widen only those shots for dialogue.
    static func frameSpeech(_ takes: [Phonation], cuts: [Int], overlap:FilmDialogueOverlap.Coverage = .init(),
                            protectedRoots:[UUID] = [], in p: inout Project) throws -> [Int] {
        guard !takes.isEmpty else { return [] }
        let invalid = DirectionFailure("说话角色的口型不可见或被其他动作覆盖，请检查素材。")
        let outside = DirectionFailure("说话角色超出画框，请调整素材后重试。")
        let clock = p.frameClock, w = Double(p.canvasWidth)/2, h = Double(p.canvasHeight)/2
        guard let total = clock.count(seconds:p.duration), total > 0, total <= 1440,
              cuts.count >= 2, cuts.count <= 25, cuts.first == 0,cuts.last == total,
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
              w.isFinite,h.isFinite,w > 0,h > 0,
              takes.allSatisfy({ take in
                  take.frame >= 0 && take.frame < total && !take.levels.isEmpty &&
                  take.levels.count <= total-take.frame &&
                  take.levels.allSatisfy { (0...4).contains($0) } &&
                  (take.active.map { !$0.isEmpty && $0.lowerBound >= 0 && $0.upperBound <= take.levels.count } ?? true)
              }) else { throw invalid }
        let shots = zip(cuts,cuts.dropFirst()).map { $0..<$1 }
        // Intersect allowable constant camera offsets across all speaking
        // frames, including mouths which were already inside the picture.
        struct OffsetLimits {
            var minX = -Double.infinity, maxX = Double.infinity
            var minY = -Double.infinity, maxY = Double.infinity
            mutating func intersect(_ x0:Double,_ x1:Double,_ y0:Double,_ y1:Double) {
                minX = max(minX,x0); maxX = min(maxX,x1)
                minY = max(minY,y0); maxY = min(maxY,y1)
            }
            var nearest:Vec2? {
                guard [minX,maxX,minY,maxY].allSatisfy(\.isFinite),
                      minX <= maxX,minY <= maxY else { return nil }
                // Small interior slack avoids roundoff at the frame edge.
                func axis(_ lo:Double,_ hi:Double) -> Double {
                    if lo <= 0,hi >= 0 { return 0 }
                    let e = min(1e-6,(hi-lo)/2)
                    return min(hi-e,max(lo+e,0))
                }
                return Vec2(axis(minX,maxX),axis(minY,maxY))
            }
        }
        struct FrameBounds {
            let frame:Int
            let box:Rect
        }
        func scan(_ takes: [Phonation], project: Project) throws -> (bad:Set<Int>,scale:[Int:Double],offset:[Int:OffsetLimits],mouths:[Int:[FrameBounds]]) {
            let resolved = try EvaluatedFraming.members(in:project)
            var bad = Set<Int>(), scales = [Int:Double](), offsets = [Int:OffsetLimits]()
            var mouths = [Int:[FrameBounds]]()
            for take in takes {
                guard let mouth = project.layer(take.target), !mouth.childIDs.isEmpty else { throw invalid }
                for (i,value) in take.levels.enumerated() where value > 0 || take.active?.contains(i) == true {
                    try Task.checkCancellation()
                    let frame = take.frame+i
                    guard let shot = shots.firstIndex(where:{ $0.contains(frame) }) else { throw invalid }
                    let pose = Pose(project:project,time:clock.seconds(frame))
                    guard let active = pose.activeSwitchChild(mouth),
                          active.id == mouth.childIDs[min(value,mouth.childIDs.count-1)],
                          let receiver = resolved[active.id],pose.isVisible(receiver) else { throw invalid }
                    if overlap.excusesCamera(take.target,frame:frame) { continue }
                    let z = pose.camera.zoom, center = pose.camera.center
                    guard z.isFinite,z > 0,center.x.isFinite,center.y.isFinite,
                          let b = EvaluatedFraming.bounds(active.id,pose:pose) else { throw outside }
                    let limit = Rect(minX:center.x-w/z,minY:center.y-h/z,maxX:center.x+w/z,maxY:center.y+h/z)
                    mouths[shot,default:[]].append(.init(frame:frame,box:b))
                    offsets[shot,default:OffsetLimits()].intersect(b.maxX-limit.maxX,b.minX-limit.minX,
                                                                   b.maxY-limit.maxY,b.minY-limit.minY)
                    if !limit.contains(Vec2(b.minX,b.minY)) || !limit.contains(Vec2(b.maxX,b.maxY)) {
                        bad.insert(shot)
                        // Uniform zoom reduction preserves the authored centre
                        // trajectory and enlarges its field of view.
                        let dx = max(abs(b.minX-center.x),abs(b.maxX-center.x))
                        let dy = max(abs(b.minY-center.y),abs(b.maxY-center.y))
                        let ratio = max(dx*z/w,dy*z/h)
                        guard ratio.isFinite,ratio > 0 else { throw outside }
                        scales[shot] = min(scales[shot] ?? 1, min(1,1/ratio)*0.999999)
                    }
                }
            }
            return (bad,scales,offsets,mouths)
        }
        let initial = try scan(takes,project:p)
        let cropped = initial.bad
        guard !cropped.isEmpty else { return [] }
        guard cropped.isDisjoint(with:overlap.timedLensLocks) else {
            throw DirectionFailure("定时推拉镜头中的说话口型超出画框。请调整站位或改用自动运镜，未重写推拉曲线。")
        }
        guard cropped.isDisjoint(with:overlap.cameraLocks) else {
            throw DirectionFailure("跨镜对白的镜头已保留，但说话口型超出画框。请调整机位或取消跨镜对白，不自动拉远。")
        }
        // A later speech pass must not overwrite a contact camera proof.
        // Other shots remain eligible for the existing speech repair.
        let contactPrefix = "director:contact-camera:"
        let contactLocks = Set(p.layers.filter { $0.parentID==nil }.flatMap { layer in
            layer.tags.compactMap { tag -> Int? in
                guard tag.hasPrefix(contactPrefix) else { return nil }
                let fields = tag.dropFirst(contactPrefix.count).split(separator:":")
                guard fields.count==3,["kept","repaired"].contains(String(fields[1])),
                      let shot = Int(fields[0]),shot>0,shot<=shots.count,
                      let count = Int(fields[2]),count>0 else { return nil }
                return shot-1
            }
        })
        guard cropped.isDisjoint(with:contactLocks) else {
            throw DirectionFailure("接触镜头已完成安全构图复检，但对白口型需要另行调整；保留接触机位，不自动覆盖。")
        }
        // Film Agent owns this simple 2D generated camera, not a user's 3D
        // camera, subject-follow rig or multi-plane lens. Never reset those.
        guard p.camera.useTrackCenter, p.camera.multiplane == nil,
              p.camera.smartChannels == nil, p.camera.subjectCues == nil else { throw outside }
        // Keep evidence of every cast member that was actually in frame
        // before repair, including silent actors. A close-up need not reveal
        // actors intentionally outside its original composition.
        guard protectedRoots.count <= 3,Set(protectedRoots).count == protectedRoots.count else { throw invalid }
        let resolved = try EvaluatedFraming.members(in:p)
        let castMembers = try protectedRoots.map { root -> [UUID] in
            guard let group = p.layer(root),group.parentID == nil,group.kind == .group else { throw invalid }
            let ids = Set(p.descendants(ofLayer:root))
            let leaves = p.layers.filter { ids.contains($0.id) && $0.isRenderable }.map(\.id)
            guard !leaves.isEmpty,leaves.count <= 256 else { throw invalid }
            return leaves
        }
         func intersection(_ box:Rect,centre:Vec2,zoom:Double) -> (Double,Double) {
            (min(centre.x+w/zoom,box.maxX)-max(centre.x-w/zoom,box.minX),
             min(centre.y+h/zoom,box.maxY)-max(centre.y-h/zoom,box.minY))
        }
        func witnesses(_ range:Range<Int>) throws -> [FrameBounds] {
            guard !castMembers.isEmpty else { return [] }
            var evidence:[FrameBounds] = []
            for frame in range {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:clock.seconds(frame))
                let c = pose.camera.center,z = pose.camera.zoom
                guard pose.depthPlanes == nil,c.x.isFinite,c.y.isFinite,z.isFinite,z > 0 else { throw outside }
                for members in castMembers {
                    var best:Rect?,area = 0.0
                    for id in members {
                        guard let layer = resolved[id],pose.isVisible(layer) else { continue }
                        guard let box = EvaluatedFraming.bounds(id,pose:pose) else { throw outside }
                        let (dx,dy) = intersection(box,centre:c,zoom:z)
                        if dx > 8,dy > 8,dx*dy > area {
                            best = box; area = dx*dy
                        }
                    }
                    if let best { evidence.append(.init(frame:frame,box:best)) }
                }
            }
            return evidence
        }
        func preservesCast(_ camera:CameraAnimation,evidence:[FrameBounds]) throws -> Bool {
            for item in evidence {
                try Task.checkCancellation()
                let t = clock.seconds(item.frame),z = camera.zoom.value(at:t)
                let c = Vec2(camera.x.value(at:t),camera.y.value(at:t))
                guard z.isFinite,z > 0,c.x.isFinite,c.y.isFinite else { return false }
                let (dx,dy) = intersection(item.box,centre:c,zoom:z)
                guard dx > 8,dy > 8 else { return false }
            }
            return true
        }
        func widen(_ track: inout Track, to value: Double, shot: Range<Int>) {
            let t0 = clock.seconds(shot.lowerBound), t1 = clock.seconds(shot.upperBound-1)
            track.keys.removeAll { t0 <= $0.time && $0.time <= t1 }
            track.setKey(time:t0,value:value,easing:.segmentStep)
            track.setKey(time:t1,value:value,easing:.segmentStep)
        }
        // Only alter independent, ordinary generated camera segments.
        func independentKeys(_ track:Track, shot:Range<Int>) -> ClosedRange<Int>? {
            guard !track.isDiscrete,!track.isMuted,track.modifier == nil,
                  !track.keys.isEmpty,track.keys.allSatisfy({ $0.motion == nil }) else { return nil }
            let first = clock.seconds(shot.lowerBound), last = clock.seconds(shot.upperBound-1)
            guard let lo = track.keys.firstIndex(where:{ $0.time == first }),
                  let hi = track.keys.lastIndex(where:{ $0.time == last }),lo <= hi,
                  (lo == 0 || track.keys[lo-1].easing == .segmentStep),
                  (hi == track.keys.count-1 || track.keys[hi].easing == .segmentStep),
                  track.keys[lo...hi].allSatisfy({ $0.easing == .linear || $0.easing == .segmentStep })
            else { return nil }
            return lo...hi
        }
        // Keep the authored zoom and relative movement. A single translation
        // must be feasible for every speaking frame and every stage viewport.
        func shiftedCentre(_ camera:CameraAnimation, shot:Range<Int>, limits:OffsetLimits) throws -> CameraAnimation? {
            var feasible = limits
            for frame in shot {
                try Task.checkCancellation()
                let time = clock.seconds(frame)
                let z = camera.zoom.value(at:time)
                let x = camera.x.value(at:time), y = camera.y.value(at:time)
                guard z.isFinite,z >= 1,x.isFinite,y.isFinite else { return nil }
                feasible.intersect(w/z-x,2*w-w/z-x,h/z-y,2*h-h/z-y)
            }
            guard let delta = feasible.nearest else { return nil }
            var result = camera
            if delta.x != 0 {
                guard let keys = independentKeys(camera.x,shot:shot) else { return nil }
                for i in keys { result.x.keys[i].value += delta.x }
            }
            if delta.y != 0 {
                guard let keys = independentKeys(camera.y,shot:shot) else { return nil }
                for i in keys { result.y.keys[i].value += delta.y }
            }
            for frame in shot {
                try Task.checkCancellation()
                let t = clock.seconds(frame), z = result.zoom.value(at:t)
                let x = result.x.value(at:t),y = result.y.value(at:t)
                guard [x,y,z].allSatisfy({ $0.isFinite }),
                      abs(x-camera.x.value(at:t)-delta.x) < 1e-7,
                      abs(y-camera.y.value(at:t)-delta.y) < 1e-7,
                      x-w/z >= -1e-7,x+w/z <= 2*w+1e-7,
                      y-h/z >= -1e-7,y+h/z <= 2*h+1e-7 else { return nil }
            }
            return result
        }
        // If translation cannot satisfy every constraint, try a uniform
        // zoom reduction while retaining the original centre trajectory.
        func reducedZoom(_ track:Track, shot:Range<Int>, scale:Double) throws -> Track? {
            guard scale.isFinite,scale > 0,scale < 1,
                  let keys = independentKeys(track,shot:shot) else { return nil }
            var result = track
            for i in keys { result.keys[i].value *= scale }
            for frame in shot {
                try Task.checkCancellation()
                let time = clock.seconds(frame)
                let z = result.value(at:time), original = track.value(at:time)
                let c = Pose(project:p,time:time).camera.center
                // Do not introduce an off-stage viewport or a zoom-in.
                guard z.isFinite,z >= 1,z <= original,c.x.isFinite,c.y.isFinite,
                      c.x-w/z >= -1e-7,c.x+w/z <= 2*w+1e-7,
                      c.y-h/z >= -1e-7,c.y+h/z <= 2*h+1e-7 else { return nil }
            }
            return result
        }
        // Third tier: solve the continuous feasible range of reciprocal
        // zoom, jointly with a constant centre shift. The minimum r retains
        // the largest original magnification within this restricted family.
        func combinedLens(_ camera:CameraAnimation,shot:Range<Int>,mouths:[FrameBounds],
                          evidence:[FrameBounds]) throws -> CameraAnimation? {
            guard !mouths.isEmpty,let zoomKeys = independentKeys(camera.zoom,shot:shot) else { return nil }
            var lowest = Double.infinity
            var xl = [AffineLensBound](),xu = [AffineLensBound]()
            var yl = [AffineLensBound](),yu = [AffineLensBound]()
            func add(_ x0:Double,_ x1:Double,_ y0:Double,_ y1:Double,
                     hx:Double,hy:Double,stage:Bool) {
                let sign = stage ? 1.0 : -1.0
                xl.append(.init(intercept:x0,slope:sign*hx))
                xu.append(.init(intercept:x1,slope:-sign*hx))
                yl.append(.init(intercept:y0,slope:sign*hy))
                yu.append(.init(intercept:y1,slope:-sign*hy))
            }
            for frame in shot {
                try Task.checkCancellation()
                let t = clock.seconds(frame),z = camera.zoom.value(at:t)
                let x = camera.x.value(at:t),y = camera.y.value(at:t)
                guard z.isFinite,z >= 1,x.isFinite,y.isFinite else { return nil }
                lowest = min(lowest,z)
                add(-x,2*w-x,-y,2*h-y,hx:w/z,hy:h/z,stage:true)
            }
            guard lowest.isFinite,lowest > 1 else { return nil }
            func addSubject(_ item:FrameBounds,margin:Double) {
                let t = clock.seconds(item.frame),z = camera.zoom.value(at:t)
                let x = camera.x.value(at:t),y = camera.y.value(at:t),b = item.box
                if margin == 0 {
                    add(b.maxX-x,b.minX-x,b.maxY-y,b.minY-y,hx:w/z,hy:h/z,stage:false)
                } else {
                    add(b.minX+margin-x,b.maxX-margin-x,b.minY+margin-y,b.maxY-margin-y,
                        hx:w/z,hy:h/z,stage:false)
                }
            }
            for item in mouths { addSubject(item,margin:0) }
            for item in evidence { addSubject(item,margin:8.000001) }
            // A non-editable centre axis must remain exactly where it was.
            if independentKeys(camera.x,shot:shot) == nil {
                xl.append(.init(intercept:0,slope:0)); xu.append(.init(intercept:0,slope:0))
            }
            if independentKeys(camera.y,shot:shot) == nil {
                yl.append(.init(intercept:0,slope:0)); yu.append(.init(intercept:0,slope:0))
            }
            guard let xr = try lensExpansionRange(lower:xl,upper:xu,maximum:lowest),
                  let yr = try lensExpansionRange(lower:yl,upper:yu,maximum:lowest) else { return nil }
            let lo = max(xr.lowerBound,yr.lowerBound),hi = min(xr.upperBound,yr.upperBound)
            guard lo <= hi else { return nil }
            // Try the least expansion, nudged into the feasible interval for
            // roundoff, then its interior and endpoint. Native checks remain
            // authoritative; do not commit a merely algebraic solution.
            let candidates = [lo+min(1e-8,(hi-lo)/2),lo+(hi-lo)/2,hi]
            for r in candidates {
                try Task.checkCancellation()
                var lens = camera
                for key in zoomKeys { lens.zoom.keys[key].value /= r }
                func bound(_ lower:[AffineLensBound],_ upper:[AffineLensBound]) -> (Double,Double) {
                    (lower.map { $0.intercept+$0.slope*r }.max() ?? .infinity,
                     upper.map { $0.intercept+$0.slope*r }.min() ?? -.infinity)
                }
                let x = bound(xl,xu),y = bound(yl,yu)
                var limits = OffsetLimits()
                limits.intersect(x.0,x.1,y.0,y.1)
                guard let shifted = try shiftedCentre(lens,shot:shot,limits:limits),
                      try preservesCast(shifted,evidence:evidence) else { continue }
                var safe = true
                for item in mouths {
                    let t = clock.seconds(item.frame),z = shifted.zoom.value(at:t)
                    let x = shifted.x.value(at:t),y = shifted.y.value(at:t),b = item.box
                    if b.minX < x-w/z || b.maxX > x+w/z || b.minY < y-h/z || b.maxY > y+h/z {
                        safe = false; break
                    }
                }
                if safe { return shifted }
            }
            return nil
        }
        // A failed reframe must not leave a partially rewritten camera.
        var candidate = p
        var castEvidence = [Int:[FrameBounds]]()
        for shot in cropped.sorted() {
            try Task.checkCancellation()
            let evidence = try witnesses(shots[shot])
            castEvidence[shot] = evidence
            if let limits = initial.offset[shot],
               let shifted = try shiftedCentre(candidate.camera,shot:shots[shot],limits:limits),
               try preservesCast(shifted,evidence:evidence) {
                candidate.camera = shifted
                continue
            }
            if let scale = initial.scale[shot],
               let reduced = try reducedZoom(candidate.camera.zoom,shot:shots[shot],scale:scale) {
                var lens = candidate.camera
                lens.zoom = reduced
                if try preservesCast(lens,evidence:evidence) {
                    candidate.camera = lens
                    continue
                }
            }
            if let combined = try combinedLens(candidate.camera,shot:shots[shot],
                                               mouths:initial.mouths[shot] ?? [],evidence:evidence) {
                candidate.camera = combined
                continue
            }
            // Existing safe fallback when the bounded local search fails.
            widen(&candidate.camera.x,to:w,shot:shots[shot])
            widen(&candidate.camera.y,to:h,shot:shots[shot])
            widen(&candidate.camera.zoom,to:1,shot:shots[shot])
        }
        try validateSpeechCameraRepair(original:p,candidate:candidate,cuts:cuts,repaired:cropped)
        guard try scan(takes,project:candidate).bad.isEmpty else { throw outside }
        // Later camera edits must not invalidate an earlier repaired shot.
        for shot in cropped.sorted() {
            guard let evidence = castEvidence[shot],try preservesCast(candidate.camera,evidence:evidence) else {
                throw DirectionFailure("对白构图返修会使原本入镜的演员出框，请调整分镜或素材。")
            }
        }
        p = candidate
        return cropped.sorted()
    }

    /// A paragraph becomes an executable shot list only through the explicit
    /// story action. Keep ordinary editor commands and quoted dialogue separate.
    static func storyBody(_ raw:String) -> String? {
        let text = DirectorRequest.withoutLocalPrefix(raw)
        if ShotTiming.claims(raw) { return ShotTiming.fields(raw)?.body ?? "" }
        for prefix in ["剧情成片：","剧情成片:","故事成片：","故事成片:"] where text.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
        }
        // Match only an affirmative delivery header with an explicit story
        // boundary. Raw narrative, tutorials, storyboard-only requests and
        // asset edits must not acquire permission to render an MP4.
        let source = #"(?:剧情文字|剧情文本|剧情|故事|剧本)"#
        let output = #"(?:一(?:部|段|支|个)\s*)?(?:(?:影视级|电影级|专业级)\s*(?:的\s*)?)?(?:2[Dd]\s*)?(?:动画短片|动画电影|动画视频|动画|短片|电影|视频|成片)"#
        let polite = #"^(?:(?:请(?:你)?|帮我|麻烦你)\s*)?"#
        let reference = #"(?:(?:以下|下面|这段|这份|这则|上述|一段|一份|一则)\s*(?:的\s*)?)?"#
        let separator = #"[ \t]*(?:[:：]|\r?\n)"#
        let patterns = [
            polite + #"(?:根据|按照|基于|用|把|将)\s*"# + reference + source + #"\s*[,，]?\s*(?:直接\s*|自动\s*|一键\s*)?(?:直出|生成|制作成?|创作成?|输出为?|导出|做成|拍成)\s*"# + output + separator,
            polite + #"(?:直接\s*|自动\s*|一键\s*)?(?:生成|制作|创作|输出|拍摄|做)\s*"# + output + #"\s*[，,。；;：:\r\n]\s*(?:以下|下面)?\s*(?:的\s*)?"# + source + #"\s*(?:如下|内容如下|内容为|是)"# + separator
        ]
        for pattern in patterns {
            if let prefix = text.range(of:pattern,options:.regularExpression) {
                return String(text[prefix.upperBound...]).trimmingCharacters(in:.whitespacesAndNewlines)
            }
        }
        return nil
    }

    static func storyBeats(_ text:String) -> [String] {
        text.replacingOccurrences(of:#"[，,]\s*(?=然后|接着|随后|最后|紧接着)"#,with:"。",options:.regularExpression)
            .replacingOccurrences(of:#"(?<=[走跑步手])(?=然后|接着|随后|紧接着)"#,with:"。",options:.regularExpression)
            .components(separatedBy:CharacterSet(charactersIn:"。！？!?；;\r\n"))
            .map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// One canonical alignment for authored beats, synthetic coverage and
    /// local dialogue. Synthetic shots have no authored action or control.
    static func authoredShotIndex(_ beat:Int,count:Int) -> Int {
        beat + (count == 1 ? 1 : 0)
    }

    static func shotBeatAlignment(_ beats:[String]) -> [String?] {
        if beats.count == 1 { return [nil,beats[0],nil] }
        if beats.count == 2 { return [beats[0],beats[1],nil] }
        return beats.map { Optional($0) }
    }

    /// Opt in only on a separate, unquoted control phrase. This cannot
    /// replace user-supplied scenery or be enabled by a provider response.
    private static func storyControl(_ labels:Set<String>,in brief:String) -> Bool {
        guard let body = storyBody(routingBrief(brief)) else { return false }
        return body.components(separatedBy:CharacterSet(charactersIn:"，,。；;！？!?\n"))
            .contains { labels.contains($0.trimmingCharacters(in:.whitespacesAndNewlines)) }
    }

    static func cinematicSet(_ brief:String) -> Bool {
        storyControl(["电影布景","电影级布景","影视级布景"],in:brief)
    }

    static func wantsShotReverseShot(_ brief:String) -> Bool {
        storyControl(["对话正反打","正反打"],in:brief)
    }

    struct DialogueLens {
        private struct Profile {
            let root:Layer, face:Layer, eye:Layer
            let facing:Double

            init?(mouth id:UUID,in p:Project) {
                guard let mouth = p.layer(id), mouth.kind == .switchLayer, mouth.tags.contains("mouth"),
                      let parent = mouth.parentID, let face = p.layer(parent), face.kind == .group,
                      let ancestor = face.parentID, let root = p.layer(ancestor), root.parentID == nil else { return nil }
                let eyes = face.childIDs.compactMap { p.layer($0) }.filter { $0.tags.contains("film-eyes") }
                guard eyes.count == 1, let eye = eyes.first, eye.parentID == parent,
                      !eye.bounds.isEmpty, !mouth.bounds.isEmpty, !face.bounds.isEmpty,
                      eye.bounds.maxY < mouth.bounds.minY else { return nil }
                let iris = eye.bounds.center.x-face.pivot.x
                let lips = mouth.bounds.center.x-face.pivot.x
                let margin = face.bounds.width*0.12
                // The verified head group must have one visible eye and both
                // landmarks on one side of its original rig pivot. No flip,
                // generation or guess on a mouth-only, frontal or foreign rig.
                guard abs(iris) >= margin, abs(lips) >= margin, iris*lips > 0 else { return nil }
                self.root = root; self.face = face; self.eye = eye
                self.facing = iris > 0 ? 1 : -1
            }

            func sample(_ pose:Pose) -> Sample? {
                guard let m = pose.layerTransform[face.id], let e = pose.layerTransform[eye.id],
                      pose.isVisible(eye), let rootMatrix = pose.layerTransform[root.id] else { return nil }
                let b = face.bounds
                let corners = [Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.maxX,b.maxY),Vec2(b.minX,b.maxY)]
                let position = rootMatrix.apply(root.pivot).x
                return Sample(eye:e.apply(eye.bounds.center),head:Rect.bounding(points:corners.map { m.apply($0) }),
                              rootX:position,facing:m.a*facing)
            }
        }
        private struct Sample {
            let eye:Vec2, head:Rect, rootX:Double, facing:Double
        }
        private struct Lens {
            let x:Double, y:Double, z:Double
            func xOf(_ x:Double)->Double { 960+(x-self.x)*z }
            func yOf(_ y:Double)->Double { 540+(y-self.y)*z }
            func holds(_ box:Rect,margin:Double)->Bool {
                xOf(box.minX) >= margin && xOf(box.maxX) <= 1920-margin &&
                yOf(box.minY) >= margin && yOf(box.maxY) <= 1080-margin
            }
        }

        /// Work once on real generated flat-stage poses. Only a run of
        /// alternating single speakers with an adjacent establishing beat
        /// in the same set qualifies. No new beats, switches, poses or media.
        static func apply(brief:String,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                          actors:[Int:Int],slots:[VoicePlan.Slot],mouths:[Int:UUID],into p:inout Project) throws -> [Int] {
            guard wantsShotReverseShot(brief), let body = storyBody(brief), board.cast.count == 2,
                  cuts.count == places.count, cuts.count == board.shots.count,
                  p.canvasWidth == 1920, p.canvasHeight == 1080, p.frameRate == 24,
                  p.camera.useTrackCenter, p.camera.multiplane == nil,
                  p.camera.subjectCues == nil, p.camera.smartChannels == nil,
                  let l = mouths[0].flatMap({ Profile(mouth:$0,in:p) }),
                  let r = mouths[1].flatMap({ Profile(mouth:$0,in:p) }), l.root.id != r.root.id else { return [] }
            let beats = storyBeats(body), profiles = [l,r]
            guard beats.count == cuts.count, beats.count >= 3 else { return [] }
            let protected = ["固定机位","锁定机位","定镜","横移","摇镜","推近","拉远","全景","同框","双人","越轴","俯视","仰视","大特写"]
            let staticMoves:Set<String> = ["静候","表情","点头","摇头","回望","挥手"]
            func locked(_ i:Int) -> Bool { board.shots[i].cameraTiming != nil || protected.contains(where:beats[i].contains) }
            var speakers = [Int:Int](), starts = Set<Int>(), occupied = Set<Int>()
            for (i,slot) in slots.enumerated() {
                // An earlier line can continue across an editorial cut.
                // Its range still rules out a silent establishing shot.
                occupied.formUnion(cuts.indices.filter { cuts[$0].overlaps(slot.frames) })
                guard let k = cuts.firstIndex(where:{ $0.lowerBound == slot.frames.lowerBound }) else { continue }
                if starts.insert(k).inserted, let role = actors[i] { speakers[k] = role }
                else { speakers[k] = nil }
            }
            func eligible(_ i:Int) -> Bool {
                guard let role = speakers[i], !locked(i), board.shots[i].prop == nil,
                      board.shots[i].moves.count == 2, [0,1].contains(role) else { return false }
                let moves = board.shots[i].moves
                return moves.allSatisfy(staticMoves.contains) && ["静候","表情"].contains(moves[1-role])
            }
            var replacements = [Int:Lens](), coverage = [Int]()
            var i = 1
            while i+1 < cuts.count {
                try Task.checkCancellation()
                let first = i, open = i-1
                guard !occupied.contains(open), places[open] == places[i],
                      eligible(i), eligible(i+1), places[i] == places[i+1],
                      speakers[i] != speakers[i+1] else { i += 1; continue }
                i += 2
                while i < cuts.count, places[i] == places[first], eligible(i), speakers[i] != speakers[i-1] { i += 1 }
                let run = first..<i, wide = Lens(x:960,y:540,z:1)
                var observations = [Int:[[Sample]]]()
                var safe = true
                for k in open..<i {
                    var rows = [[Sample]]()
                    for f in cuts[k] {
                        try Task.checkCancellation()
                        let pose = Pose(project:p,time:p.frameClock.seconds(f))
                        guard let a = profiles[0].sample(pose), let b = profiles[1].sample(pose),
                              a.facing > 0.30, b.facing < -0.30, a.rootX+120 < b.rootX else { safe = false; break }
                        if k == open {
                            let c = pose.camera
                            let lens = locked(k) ? Lens(x:c.center.x,y:c.center.y,z:c.zoom) : wide
                            guard lens.holds(a.head,margin:32),lens.holds(b.head,margin:32),
                                  lens.xOf(a.eye.x) + 120 < lens.xOf(b.eye.x) else { safe = false; break }
                        } else { rows.append([a,b]) }
                    }
                    if !safe { break }
                    observations[k] = rows
                }
                guard safe else { continue }
                // Both directions must fit the same focal length. Keep each
                // camera locked within its beat so a nod does not drag it.
                for zoomStep in stride(from:48,through:36,by:-1) {
                    let z = Double(zoomStep)/20
                    var lenses = [Int:Lens]()
                    for k in run {
                        guard let role = speakers[k], let rows = observations[k], let first = rows.first,
                              let last = rows.last else { break }
                        let aim = (first[role].eye+last[role].eye)*0.5
                        let x = role == 0 ? 646.0 : 1274.0
                        let y = 398.0
                        let lens = Lens(x:aim.x+(960-x)/z,y:aim.y+(540-y)/z,z:z)
                        guard lens.x >= 960/z, lens.x <= 1920-960/z, lens.y >= 540/z, lens.y <= 1080-540/z,
                              rows.allSatisfy({ row in
                                  let own = row[role], other = row[1-role].head
                                  return abs(lens.xOf(own.eye.x)-x) <= 54 && abs(lens.yOf(own.eye.y)-y) <= 32 &&
                                      lens.holds(own.head,margin:52) &&
                                      (role == 0 ? lens.xOf(other.minX) >= 1920 : lens.xOf(other.maxX) <= 0)
                              }) else { break }
                        lenses[k] = lens
                    }
                    guard lenses.count == run.count else { continue }
                    if !locked(open) { replacements[open] = wide }
                    replacements.merge(lenses) { saved,_ in saved }
                    coverage.append(contentsOf:run)
                    break
                }
            }
            guard !replacements.isEmpty else { return [] }
            func replace(_ track:inout Track, value: (Lens)->Double) {
                let ranges = replacements.keys.sorted()
                for k in ranges {
                    let cut = cuts[k], stamp = p.frameClock.seconds
                    track.keys.removeAll { stamp(cut.lowerBound) <= $0.time && $0.time <= stamp(cut.upperBound-1) }
                    let v = value(replacements[k]!)
                    track.setKey(time:stamp(cut.lowerBound),value:v,easing:.segmentStep)
                    track.setKey(time:stamp(cut.upperBound-1),value:v,easing:.segmentStep)
                }
            }
            var camera = p.camera
            replace(&camera.x,value:{ $0.x }); replace(&camera.y,value:{ $0.y }); replace(&camera.zoom,value:{ $0.z })
            p.camera = camera
            return coverage
        }
    }

    /// A fallback director for local actors. Track actor positions across
    /// cuts. Do not let a verb in one sentence move every actor in the film.
    private static let expressionWords = ["惊讶","惊喜","吃惊","开心","笑","难过","伤心","担心","生气","皱眉","眨眼","闭眼","睁眼","抬眼","垂眼","望向","看向","注视","看着","望着","向左看","向右看","向左望","向右望"]

    /// A gaze recipient is an object of the verb, not another performer.
    /// Only explicit, unambiguous cast names are accepted.
    private static func gazeRecipient(_ phrase:String, names:[String]) -> Int? {
        let verbs = ["望向","看向","注视","看着","望着"]
        guard let hit = verbs.compactMap({ phrase.range(of:$0) }).min(by:{ $0.lowerBound < $1.lowerBound }) else { return nil }
        let suffix = String(phrase[hit.upperBound...])
        let targets = cast(suffix).compactMap { names.firstIndex(of:$0) }
        return targets.count == 1 ? targets[0] : nil
    }

    /// Only explicit coordinated subjects are plural. A named object of
    /// “看向/抛给” must not be treated as a second performer.
    static func coordinatedSubjects(_ phrase:String) -> [String] {
        let parts = phrase.components(separatedBy:CharacterSet(charactersIn:"和与及"))
        guard parts.count >= 2 else { return [] }
        let actionWords = expressionWords + ["走","跑","奔","跳","跃","挥手","招手","点头","摇头","鞠躬","弯腰","蹲","躲","闪避","回望","回头","离开","退场","靠近","追","前行","散步","迈步","蓄力","抛","扔","接住","握手","拥抱","共同抬举","共同搬运","搬运","共同推拉","推拉","抬起","开口","说","看"]
        var actors = [String]()
        for part in parts.dropLast() {
            guard !actionWords.contains(where:part.contains), let actor = cast(part).first,
                  cast(part).count == 1, !actors.contains(actor) else { return [] }
            actors.append(actor)
        }
        guard let last = parts.last, let actor = cast(last).first,
              !actors.contains(actor) else { return [] }
        // The final subject must precede the first recognized performance verb.
        guard let verb = actionWords.compactMap({ last.range(of:$0)?.lowerBound }).min(),
              cast(String(last[..<verb])) == [actor] else { return [] }
        actors.append(actor)
        return actors
    }

    /// Keep the speech track strictly 0...3. Mood is editable point animation
    /// on each of the same four cels, not another switch or a second mouth.
    /// The paths match the topology of prepareSpeaker, including tongue/teeth.
    private enum MouthMood: Int {
        case smile, worried, surprised

        func drawings(reflected: Bool) -> [VectorArt] {
            let paths: [String]
            switch self {
            case .smile: return [] // use each authored cel unchanged
            case .worried:
                paths = [
                    "7E3A32 M84 -323 Q111 -349 134 -333 Q108 -339 84 -323 Z",
                    "643032 M84 -323 Q109 -349 133 -332 Q109 -333 84 -323 Z",
                    """
                    462333 M83 -323 Q109 -350 133 -332 Q109 -315 83 -323 Z
                    ED967D M94 -322 Q106 -328 117 -324 Q107 -321 94 -322 Z
                    """,
                    """
                    3A2133 M82 -323 Q108 -355 133 -332 Q108 -303 82 -323 Z
                    FBD7BB M91 -331 Q110 -345 126 -335 Q110 -336 91 -331 Z
                    ED806D M94 -319 Q105 -327 116 -321 Q106 -315 94 -319 Z
                    """
                ]
            case .surprised:
                paths = [
                    "7E3A32 M98 -331 Q109 -336 121 -333 Q111 -326 98 -331 Z",
                    "643032 M97 -331 Q109 -344 122 -333 Q111 -318 97 -331 Z",
                    """
                    462333 M96 -331 Q109 -351 123 -333 Q112 -310 96 -331 Z
                    ED967D M103 -325 Q109 -329 117 -325 Q110 -320 103 -325 Z
                    """,
                    """
                    3A2133 M95 -331 Q109 -359 124 -333 Q110 -302 95 -331 Z
                    FBD7BB M101 -339 Q110 -348 118 -340 Q110 -339 101 -339 Z
                    ED806D M101 -323 Q110 -328 118 -323 Q110 -315 101 -323 Z
                    """
                ]
            }
            return paths.map { path in
                let part = DirectorPart("口型",0,0,path)
                return (reflected ? part.lookingLeft() : part).art
            }
        }
    }

    private static func performMouth(_ moods:[MouthMood], cuts:[Range<Int>], face:Layer,
                                     reflected:Bool, in p:inout Project) throws {
        guard moods.contains(where:{ $0 != .smile }) else { return }
        let invalid = DirectionFailure("无法保留这位演员的表情口型，请重新制作。")
        guard moods.count == cuts.count,
              let owner = p.layers.firstIndex(where:{ $0.parentID == face.id && $0.kind == .switchLayer && $0.tags.contains("mouth") }),
              p.layers[owner].childIDs.count == 4 else { throw invalid }
        let worried = MouthMood.worried.drawings(reflected:reflected)
        let surprised = MouthMood.surprised.drawings(reflected:reflected)
        try keyMouth(owner,cuts:cuts,in:&p) { level, base in
            let poses = [base,worried[level],surprised[level]]
            return moods.map { poses[$0.rawValue] }
        }
    }

    /// The dry take owns the switch. The director owns only the point keys
    /// of each exposure, so an artist can retake one without erasing the other.
    private static func keyMouth(_ owner:Int, cuts:[Range<Int>], in p:inout Project,
                                 posesForCel:(Int,VectorArt) -> [VectorArt]) throws {
        let invalid = DirectionFailure("无法保留这位演员的表情口型，请重新制作。")
        let ids = p.layers[owner].childIDs
        for (level,id) in ids.enumerated() {
            try Task.checkCancellation()
            guard let i = p.layerIndex(id), let base = p.layers[i].art, p.layers[i].parentID == p.layers[owner].id,
                  p.layers[i].pointAnimation == nil else { throw invalid }
            var cel = p.layers[i]
            let poses = posesForCel(level,base)
            guard poses.count == cuts.count, poses.allSatisfy({ $0.pointTopology == base.pointTopology }) else { throw invalid }
            var track = VectorPointAnimation(art:base)
            for (shot,art) in poses.enumerated() {
                cel.bounds = cel.bounds.union(art.bounds)
                track.keys.append(VectorPointKey(time:p.frameClock.seconds(cuts[shot].lowerBound),
                    positions:PointEditing.points(in:art).map(\.position),easing:.linear,hold:true))
            }
            try track.validate(for:base)
            cel.tags.append("film-mouth-expression")
            cel.pointAnimation = track
            p.layers[i] = cel
            p.layers[owner].bounds = p.layers[owner].bounds.union(cel.bounds)
        }
    }

    private enum DrawnMood {
        case neutral, happy, worried, surprised, angry
        init(_ token:String) {
            if ["惊讶","惊喜","吃惊"].contains(where:token.contains) { self = .surprised }
            else if ["担心","伤心","难过"].contains(where:token.contains) { self = .worried }
            else if ["皱眉","生气"].contains(where:token.contains) { self = .angry }
            else if ["开心","笑"].contains(where:token.contains) { self = .happy }
            else { self = .neutral }
        }

        // Positive determinant, the same transform for every contour and
        // handle in all four cels. No stock paths or guessed fill colours.
        // Limit expansion by the clearance of the entire mouth bank, not
        // by each individual cel, to avoid drift or pumping between vowels.
        func transform(mouth:Rect, in head:Rect, facing:Double) -> AffineTransform {
            let sx, sy, slope:Double
            switch self {
            case .neutral: return .identity
            case .happy: (sx,sy,slope) = (1.15,0.92,0.17)
            case .worried: (sx,sy,slope) = (0.86,0.95,-0.19)
            case .angry: (sx,sy,slope) = (0.94,0.74,-0.12)
            case .surprised: (sx,sy,slope) = (0.64,1.26,0)
            }
            let anchor = mouth.center
            let halfWidth = min(anchor.x-head.minX,head.maxX-anchor.x)
            let halfHeight = min(anchor.y-head.minY,head.maxY-anchor.y)
            let x = min(sx,2*halfWidth/mouth.width)
            let y = min(sy,2*halfHeight/mouth.height)
            let limit = max(0,(2*halfHeight-y*mouth.height)/mouth.width)
            let tilt = min(limit,max(-limit,slope*facing))
            return .init(a:x,b:tilt,c:0,d:y,tx:(1-x)*anchor.x,ty:(1-y)*anchor.y-tilt*anchor.x)
        }

        var eyes:(height:Double,lift:Double,angle:Double) {
            switch self {
            case .neutral: return (1,0,0)
            case .happy: return (0.52,0.18,-6)
            case .worried: return (0.79,0.21,-18)
            case .angry: return (0.66,-0.15,17)
            case .surprised: return (1.25,0.4,0)
            }
        }
    }

    /// Only external delivery marks (not spoken text) direct these keys.
    /// Keep the pupil in the same layer as the white: later eyelid keys,
    /// a head turn and bone edits must transform both in exactly the same way.
    private static func keyDrawnPupil(_ eye:inout Layer, count:Int, facing:Double,
                                      cuts:[Range<Int>], cues:[String], moods:[DrawnMood],
                                      attending:Set<Int>, project:Project) throws {
        guard let art = eye.art, let travel = DirectorDrawing.Speaking.PupilTravel(art:art,count:count) else { return }
        let points = PointEditing.points(in:art)
        var track = VectorPointAnimation(art:art)
        var moved = false
        for (k,cut) in cuts.enumerated() {
            try Task.checkCancellation()
            guard !cut.isEmpty else { continue }
            let direction:Vec2
            if cues[k].contains("抬眼") { direction = Vec2(0,-1) }
            else if cues[k].contains("垂眼") { direction = Vec2(0,1) }
            else {
                switch moods[k] {
                case .worried: direction = Vec2(-0.45*facing,0.84)
                case .surprised: direction = Vec2(0.65*facing,-0.68)
                case .angry: direction = Vec2(facing,0)
                case .happy: direction = Vec2(0.42*facing,-0.32)
                case .neutral: direction = attending.contains(k) ? Vec2(0.73*facing,0) : .zero
                }
            }
            let start = cut.lowerBound, last = cut.upperBound-1
            // All handles and anchors travel as one. Monotone interpolation
            // between these translations stays in the certified inset disc.
            func pose(_ frame:Int,_ delta:Vec2) {
                let positions = points.map { $0.ref.shape < travel.firstShape ? $0.position : $0.position+delta }
                track.keys.append(VectorPointKey(time:project.frameClock.seconds(frame),positions:positions,
                                                 easing:.easeInOut,hold:frame == last))
            }
            pose(start,.zero)
            guard direction != .zero, cut.count >= 7 else { continue }
            let delta = direction*travel.radius
            pose(start+2,delta)
            pose(last-3,delta)
            pose(last,.zero)
            moved = true
        }
        guard moved else { return }
        try track.validate(for:art)
        eye.pointAnimation = track
        eye.tags.append("film-pupil")
    }

    /// Only the freshly validated director drawing is eligible. A pasted
    /// branch, even with identical names, tags or colours, has its own rig.
    static func performDrawing(_ target:UUID, for actor:Int, name:String,
                               guide:DirectorDrawing.Speaking.Guide?, cuts:[Range<Int>],
                               slots:[VoicePlan.Slot], roles:[Int:Int], in p:inout Project) throws -> Int {
        var pupilKeys = 0
        let invalid = DirectionFailure("原画面部结构已改变，未覆盖已有角色绑定。")
        guard let owner = p.layerIndex(target), let parent = p.layers[owner].parentID,
              let face = p.layerIndex(parent), p.layers[face].childIDs.count == 2,
              p.layers[face].childIDs.last == target, let headID = p.layers[face].childIDs.first,
              let h = p.layerIndex(headID), let ink = p.layers[h].art, p.layers[h].pointAnimation == nil,
              p.layers[owner].kind == .switchLayer, p.layers[owner].childIDs.count == 4 else { throw invalid }
        var cues = Array(repeating:"",count:cuts.count)
        for i in slots.indices where roles[i] == actor {
            guard let k = cuts.firstIndex(where:{ $0.lowerBound == slots[i].frames.lowerBound }) else { throw invalid }
            cues[k] = slots[i].acting
        }
        let moods = cues.map(DrawnMood.init)
        let lip = p.layers[owner].bounds, head = ink.bounds
        guard !lip.isEmpty, !head.isEmpty, head.contains(Vec2(lip.minX,lip.minY)),
              head.contains(Vec2(lip.maxX,lip.maxY)) else { throw invalid }
        let facing:Double = actor == 0 ? 1 : -1
        var space = head
        if let guide {
            guard ink.shapes.count > guide.eyes+guide.brows else { throw invalid }
            let top = ink.shapes.suffix(guide.eyes+guide.brows)
            var eye = DirectorStage.vector(name+" · 眼神",Array(top.prefix(guide.eyes)),p.layers[h].order+1)
            var brow = DirectorStage.vector(name+" · 眉毛",Array(top.suffix(guide.brows)),p.layers[h].order+2)
            let e = eye.bounds, b = brow.bounds
            guard !e.isEmpty, !b.isEmpty, b.maxY <= e.minY, e.maxY < lip.minY else { throw invalid }
            let gap = e.minY-b.maxY
            let clearance = min(b.minX-head.minX,head.maxX-b.maxX,b.minY-head.minY,gap)
            let turn = max(0,clearance)*0.45 / hypot(b.width/2,b.height/2) * Angle.rad2deg
            // Leave room for the brow above, and for both an enlarged eye
            // and a wider vowel below. The two channels can never compete
            // for the entire same gap.
            let lower = (e.maxY+lip.minY)/2
            let maxHeight = 1+2*min(gap*0.3,lower-e.maxY)/e.height
            space.minY = lower
            eye.tags.append("film-eyes"); brow.tags.append("film-brow")
            eye.parentID = parent; brow.parentID = parent
            DirectorStage.inheritDrawnHeadBinding(p.layers[h],into:&eye,in:p)
            DirectorStage.inheritDrawnHeadBinding(p.layers[h],into:&brow,in:p)
            for (k,cut) in cuts.enumerated() {
                try Task.checkCancellation()
                let first = cut.lowerBound, last = cut.upperBound-1
                let beat = first + cut.count*2/5
                let blink = cues[k].contains("眨眼") || (moods[k] == .neutral && (k+actor*2)%3 == 1)
                let mark = moods[k].eyes
                let lift = min((b.minY-head.minY)*0.5,max(-gap*0.2,mark.lift*e.height))
                let angle = facing*min(turn,max(-turn,mark.angle))
                var samples = Set([first,first+3,beat,last-3,last])
                if blink { samples.formUnion([beat-2,beat+1,beat+3]) }
                for f in samples.sorted() where cut.contains(f) {
                    let time = p.frameClock.seconds(f)
                    let amount = min(1,Double(f-first)/3,Double(last-f)/3)
                    let shut = blink && (beat...beat+1).contains(f)
                    let scale = shut ? 0.08 : 1+(min(mark.height,maxHeight)-1)*amount
                    let ease:Easing = f == last ? .segmentStep : .easeInOut
                    eye.anim.scaleY.setKey(time:time,value:scale,easing:ease)
                    brow.anim.y.setKey(time:time,value:-lift*amount,easing:ease)
                    brow.anim.rotation.setKey(time:time,value:angle*amount,easing:ease)
                }
            }
            if let count = guide.pupilInk {
                var attending = Set<Int>()
                for i in slots.indices where roles[i] != nil && roles[i] != actor {
                    for k in cuts.indices where slots[i].frames.overlaps(cuts[k]) { attending.insert(k) }
                }
                try keyDrawnPupil(&eye,count:count,facing:facing,cuts:cuts,cues:cues,moods:moods,
                                  attending:attending,project:p)
                pupilKeys = eye.pointAnimation?.keys.count ?? 0
            }
            p.layers[h].art = VectorArt(shapes:Array(ink.shapes.dropLast(top.count)))
            p.layers[face].childIDs = [headID,eye.id,brow.id,target]
            p.layers[owner].order = p.layers[h].order+3
            p.layers += [eye,brow]
        }
        guard moods.contains(where:{ $0 != .neutral }) else { return pupilKeys }
        let transforms = moods.map { $0.transform(mouth:lip,in:space,facing:facing) }
        try keyMouth(owner,cuts:cuts,in:&p) { _,base in
            transforms.map { $0 == .identity ? base : base.transformed(by:$0) }
        }
        return pupilKeys
    }

    /// Split only our own profile drawings. Preserve the existing animated
    /// parent, including an already installed dialogue switch.
    static func performFaces(_ board:DirectorBoard,seconds:Int,in p:inout Project) throws {
        let cuts = board.cuts(seconds)
        let names = board.cast.map(\.name)
        let roots = board.cast.enumerated().map { actor,role in
            p.layers.firstIndex(where:{ $0.parentID == nil && $0.order == 30+actor*50 && $0.name == role.name })
        }
        // The director writes a top-level stage translation for every actor.
        // Keep its actual animated origin, including nonzero imported pivots,
        // rather than assuming which way each stock profile is facing.
        func stageX(_ actor:Int,_ time:Double) -> Double? {
            guard roots.indices.contains(actor),let index = roots[actor] else { return nil }
            let layer = p.layers[index]
            return layer.pivot.x+layer.anim.x.value(at:time)
        }
        for (actor,role) in board.cast.enumerated() where role.design == "侧面分层原画" {
            let name = role.name
            let robot = name == "机器人"
            guard let root = p.layers.firstIndex(where: { $0.parentID == nil && $0.order == 30+actor*50 && $0.name == name }),
                  let slot = p.layers[root].childIDs.firstIndex(where:{ id in
                      p.layer(id)?.name == name+" · 头" || p.layer(id)?.name == name+" · 面部"
                  }), let owner = p.layers.firstIndex(where:{ $0.id == p.layers[root].childIDs[slot] }) else { continue }
            let speaking = p.layers[owner].kind == .group
            let headIndex = speaking ? p.layers.firstIndex(where:{ $0.parentID == p.layers[owner].id && $0.name == name+" · 头" }) : owner
            guard let h = headIndex, var art = p.layers[h].art else { continue }
            var head = p.layers[h]
            var face = p.layers[owner]
            if !speaking {
                face = Layer(name:name+" · 面部",kind:.group,parentID:head.parentID,order:head.order,
                             pivot:head.pivot,bounds:head.bounds,tags:[LinkedScene.stackTag],anim:head.anim)
                head.parentID = face.id
                head.anim = .init()
                face.childIDs = [head.id]
            }
            let eyes = robot ? ["9FFCE7","F6E09A"] : ["392B32","121D30","FFF5D9"]
            func isEye(_ s:VectorShape) -> Bool { eyes.contains(String(s.fillHex.uppercased().suffix(6))) }
            let eyeArt = art.shapes.filter(isEye)
            let browArt = art.shapes.filter { !robot && $0.fillHex.uppercased().hasSuffix("522D31") }
            guard eyeArt.count == eyes.count, robot || browArt.count == 1 else { continue }
            art.shapes.removeAll { isEye($0) || (!robot && $0.fillHex.uppercased().hasSuffix("522D31")) }
            var lips = [Layer]()
            if !speaking && !robot, let smile = art.shapes.last, smile.fillHex.uppercased().hasSuffix("7E3A32") {
                art.shapes.removeLast()
                lips.append(DirectorStage.vector(name+" · 微笑",[smile],head.order+1))
                let poses = [("担忧","7E3A32 M84 -323 Q111 -349 134 -333 Q108 -339 84 -323 Z"),
                             ("惊讶","572B36 M98 -331 Q113 -347 121 -332 Q129 -310 109 -312 Q91 -311 98 -331 Z")]
                for (label,path) in poses {
                    let part = DirectorPart(label,0,0,path)
                    lips.append(DirectorStage.vector(name+" · "+label,(actor == 0 ? part : part.lookingLeft()).art.shapes,head.order+1))
                }
                for j in lips.indices { lips[j].tags.append("film-expression") }
            }
            head.art = art
            var eye = DirectorStage.vector(name+" · 眼神",eyeArt,head.order+2)
            eye.tags.append("film-eyes")
            var brow = DirectorStage.vector(name+" · 眉毛",robot ? eyeArt : browArt,head.order+3)
            brow.tags.append("film-brow")
            let sign:Double = actor == 0 ? 1 : -1
            var closed = false
            var moods = [MouthMood]()
            var subject = 0
            for (k,shot) in board.shots.enumerated() {
                try Task.checkCancellation()
                let cut = cuts[k]
                let first = cut.lowerBound, last = cut.upperBound-1
                var cue = ""
                var recipient:Int?
                var screenDirection:Double?
                for phrase in shot.beat.components(separatedBy:CharacterSet(charactersIn:"，,、")) {
                    if let mentioned = cast(phrase).first, let i = board.cast.firstIndex(where:{ $0.name == mentioned }) { subject = i }
                    else if phrase.contains("主角") { subject = 0 }
                    let plural = coordinatedSubjects(phrase)
                    let ensemble = phrase.contains("一起") || phrase.contains("两人") || phrase.contains("大家")
                    let addressed = !plural.isEmpty ? plural.contains(name) : ensemble || actor == subject
                    if addressed && !["不要","没有","不再","并未"].contains(where:phrase.contains) {
                        cue += phrase
                        if let who = gazeRecipient(phrase,names:names),who != actor {
                            recipient = who; screenDirection = nil
                        } else if ["向左看","向左望","往左看","朝左看"].contains(where:phrase.contains) {
                            recipient = nil; screenDirection = -1
                        } else if ["向右看","向右望","往右看","朝右看"].contains(where:phrase.contains) {
                            recipient = nil; screenDirection = 1
                        }
                    }
                }
                let wide = ["惊讶","惊喜","吃惊"].contains(where:cue.contains)
                let sad = ["难过","伤心","担心"].contains(where:cue.contains)
                let angry = ["生气","皱眉"].contains(where:cue.contains)
                let joy = ["开心","笑"].contains(where:cue.contains)
                let mood: MouthMood = wide ? .surprised : (angry || sad ? .worried : .smile)
                moods.append(mood)
                for j in lips.indices {
                    lips[j].anim.opacity.setKey(time:Double(first)/24,value:j == mood.rawValue ? 1 : 0,easing:.segmentStep)
                }
                let before = closed
                if cue.contains("闭眼") { closed = true }
                if cue.contains("睁眼") { closed = false }
                let blink = !closed && !before && (cue.contains("眨眼") || (!wide && (k+actor*2)%3 == 1))
                let beat = first + max(4,cut.count*2/5)
                let strength:Double = wide ? 1.32 : joy ? 0.46 : angry ? 0.70 : sad ? 0.8 : 1
                let lift:Double = wide ? -13 : sad ? -6 : joy ? -4 : angry ? 6 : 0
                let tilt:Double = sad ? -23 : angry ? 21 : joy ? -6 : 0
                let gaze:Double = cue.contains("抬眼") ? -7 : cue.contains("垂眼") || sad ? 6 : 0
                let tracking = shot.moves[actor] == "抛出" || shot.moves[actor] == "接住"
                let prop = tracking ? shot.prop.flatMap { key in
                    p.layers.first { $0.tags.contains("film-prop:"+key) &&
                        $0.anim.opacity.value(at:Double(beat)/24) > 0.5 }
                } : nil
                var samples = Set([first,first+3,beat,last-3,last])
                if blink { samples.formUnion([beat-2,beat+1,beat+3]) }
                if tracking || recipient != nil { samples.formUnion(stride(from:first,through:last,by:3)) }
                for f in samples.sorted() {
                    let time = Double(f)/24
                    let amount = min(1,Double(f-first)/4,Double(last-f)/4)
                    let shut = (f == first ? before : closed) || (blink && (beat...beat+1).contains(f))
                    let squint = shut ? 0.08 : 1+(strength-1)*amount
                    let ease:Easing = f == last ? .segmentStep : .easeInOut
                    let reflection = p.layers[root].anim.scaleX.value(at:time) < 0 ? -1.0 : 1.0
                    var dx = ["望向","注视","看向","看着","望着"].contains(where:cue.contains) ? sign*reflection*7*amount : 0
                    var dy = gaze*amount
                    // If specified, the named recipient or screen direction
                    // takes precedence over the inferred prop-follow cue.
                    if let recipient,let targetX = stageX(recipient,time),let origin = stageX(actor,time) {
                        dx = min(7,max(-7,(targetX-origin)/32))*amount
                    } else if let screenDirection {
                        dx = screenDirection*7*amount
                    } else if let prop {
                        dx = min(9,max(-9,(prop.anim.x.value(at:time)-(stageX(actor,time) ?? p.layers[root].anim.x.value(at:time)))/32))*amount
                        dy = min(9,max(-9,(prop.anim.y.value(at:time)-486)/24))*amount
                    }
                    // dx is in screen coordinates; write it in the authored
                    // head's coordinates under a potentially mirrored root.
                    eye.anim.x.setKey(time:time,value:dx*reflection,easing:ease)
                    eye.anim.y.setKey(time:time,value:dy,easing:ease)
                    eye.anim.scaleY.setKey(time:time,value:squint,easing:ease)
                    brow.anim.y.setKey(time:time,value:lift*amount,easing:ease)
                    brow.anim.rotation.setKey(time:time,value:sign*tilt*amount,easing:ease)
                }
            }
            if speaking && !robot {
                try performMouth(moods,cuts:cuts,face:face,reflected:actor != 0,in:&p)
            }
            for var part in lips + (robot ? [eye] : [eye,brow]) {
                part.parentID = face.id
                face.childIDs.append(part.id)
                p.layers.append(part)
            }
            p.layers[h] = head
            if speaking { p.layers[owner] = face }
            else { p.layers[root].childIDs[slot] = face.id; p.layers.append(face) }
        }
    }

    /// For an explicitly directed ensemble, translate the selected actors as
    /// one formation. Clamp one shared displacement against the canvas and
    /// unselected neighbors, never move actors one by one into each other's
    /// old positions. Preserve cast order and relative spacing.
    private static func moveFormation(_ positions:inout [Int], actors:[Int], displacement:Int) {
        let selected = Set(actors)
        guard !selected.isEmpty else { return }
        var lower = Int.min, upper = Int.max
        for i in actors {
            let left = i > 0 && !selected.contains(i-1) ? positions[i-1]+25 : 12
            let right = i+1 < positions.count && !selected.contains(i+1) ? positions[i+1]-25 : 88
            lower = max(lower,left-positions[i])
            upper = min(upper,right-positions[i])
        }
        guard lower <= upper else { return }
        let step = min(upper,max(lower,displacement))
        for i in selected { positions[i] += step }
    }

    static func walkingDirection(_ phrase:String) -> Int? {
        let left = ["向左","往左","朝左","从右往左","从右向左","从右到左","右往左","右向左","walk left","walk to the left","run left","run to the left"]
        let right = ["向右","往右","朝右","从左往右","从左向右","从左到右","左往右","左向右","walk right","walk to the right","run right","run to the right"]
        let intent = phrase.replacingOccurrences(of:#"(?:向|朝|往)[左右](?:看|望|挥手|招手|横移|摇镜|推镜)"#,with:"",options:.regularExpression)
        let leftward = left.contains(where:intent.contains)
        let rightward = right.contains(where:intent.contains)
        return leftward == rightward ? nil : leftward ? -1 : 1
    }

    private static func wantsWave(_ phrase:String) -> Bool {
        let cue = phrase.replacingOccurrences(of:#"(?:不要|不用|不再|不必|并未|没有|不)\s*(?:挥手|招手)|(?:do not|don't|without)\s+(?:wave|waving)"#,
                                              with:"",options:.regularExpression)
        return ["挥手","招手","wave","waving"].contains(where:cue.contains)
    }

    static func requestsSharedCarryCut(_ brief:String) -> Bool {
        let text = routingBrief(brief)
        return requestsSharedCarry(text) &&
            ["搬运接切","跨镜连续搬运"].contains(where:text.contains) &&
            !["不要搬运接切","不用搬运接切","不做搬运接切","不要跨镜连续搬运"].contains(where:text.contains)
    }

    static func requestsSharedCarry(_ brief:String) -> Bool {
        let text = routingBrief(brief)
        return text.contains("箱子") &&
            ["共同搬运","一起搬运","合力搬运","两人搬运","一起抬着箱子走"].contains(where:text.contains) &&
            !["不要搬","不搬","没有搬","并未搬","不用搬","不要共同搬","不要一起搬","不再搬","不要一起抬"].contains(where:text.contains)
    }

    /// Match affirmative handshake wording, not a bare occurrence of the
    /// action name inside a prohibition or a quoted line of dialogue.
    static func requestsHandshake(_ brief:String) -> Bool {
        let text = routingBrief(brief)
        let negated = #"(?:不要|不用|不再|不必|不能|不可|没有|并未|拒绝|禁止|不)\s*(?:互相|相互|一起|共同|再)?\s*握手"#
        return text.contains("握手") && text.range(of:negated,options:.regularExpression)==nil
    }

    /// Only an explicit pair approach followed immediately by an
    /// interaction may reduce the ordinary local walking gap.
    static func contactApproachGap(_ nextBeat:String) -> Int? {
        if requestsEmbrace(nextBeat) { return 8 }
        if requestsHandshake(nextBeat) || requestsSharedLift(nextBeat) ||
            requestsSharedPushPull(nextBeat) || requestsSharedCarry(nextBeat) { return 18 }
        return nil
    }

    static func contactApproachPositions(_ positions:[Int],gap:Int) -> [Int]? {
        guard positions.count==2,positions.allSatisfy({ (12...88).contains($0) }),
              positions[0]<positions[1],gap==8 || gap==18 else { return nil }
        // Never separate an already closer pair in an approach action.
        guard positions[1]-positions[0]>gap else { return positions }
        let centre = (positions[0]+positions[1])/2
        let left = max(12,min(88-gap,centre-gap/2))
        return [left,left+gap]
    }

    static func requestsEmbrace(_ brief:String) -> Bool {
        let text = routingBrief(brief)
        return text.contains("拥抱") &&
            !["不要拥抱","不拥抱","没有拥抱","并未拥抱","不用拥抱","不再拥抱","拒绝拥抱"].contains(where:text.contains)
    }

    static func requestsSharedPushPull(_ brief:String) -> Bool {
        let text = routingBrief(brief)
        return text.contains("箱子") &&
            ["共同推拉","一起推拉","两人推拉","双人推拉","合力推拉"].contains(where:text.contains) &&
            !["不要推","不推","没有推","并未推","不用推","不要共同推","不要一起推","不再推","禁止推拉"].contains(where:text.contains)
    }

    static func requestsSharedLift(_ brief:String) -> Bool {
        let text = routingBrief(brief)
        return text.contains("箱子") &&
            ["共同抬举","共同抬起","一起抬起","合力抬起","两人抬起"].contains(where:text.contains) &&
            !["不要抬","不抬","没有抬","并未抬","不用抬","不要共同抬","不要一起抬","不再抬"].contains(where:text.contains)
    }

    static func paragraphShots(_ brief:String, names:[String]) throws -> [DirectorBoard.Shot]? {
        guard let body = storyBody(brief) else { return nil }
        let authored = storyBeats(body)
        guard !authored.isEmpty, authored.count <= 24 else {
            throw DirectionFailure("本机分镜支持 1–24 句剧情。长故事请分场制作。")
        }
        let beats = shotBeatAlignment(authored).enumerated().map { i,beat in
            beat ?? (i == 0 ? "全景入画" : "拉远，定格")
        }
        if names.isEmpty {
            return beats.enumerated().map { i,beat in
                .init(beat:String(beat.prefix(90)),lens:i == 0 ? "全景" : beat.contains("拉远") ? "拉远" : "推进",
                      moves:[],end:[],weight:3)
            }
        }
        let n = names.count
        var positions = n == 1 ? [34] : n == 2 ? [19,84] : [16,50,84]
        var subject = 0
        var shots = [DirectorBoard.Shot]()
        for (i,beat) in beats.enumerated() {
            var moves = Array(repeating:"静候",count:n)
            var carry:(actor:Int,prop:String)?
            // The operator label contains “走” and can contain “双人”.
            // Neither token is itself an actor action or a lens choice.
            let clauses = beat.components(separatedBy:CharacterSet(charactersIn:"，,、"))
                .filter { !FilmWalkMatch.flagged($0) }
            let lensText = clauses.joined(separator:"，")
            for phrase in clauses {
                let actors = cast(phrase).compactMap { names.firstIndex(of:$0) }
                if let actor = actors.first { subject = actor }
                else if phrase.contains("主角") { subject = 0 }
                let group = phrase.contains("一起") || phrase.contains("两人") || phrase.contains("大家")
                let namedGroup = coordinatedSubjects(phrase).compactMap { names.firstIndex(of:$0) }
                let targets = !namedGroup.isEmpty ? namedGroup : group ? Array(names.indices) : [subject]
                let verb: String
                if ["没有","不再","不要","并未"].contains(where:phrase.contains) { continue }
                if n==2,beats.indices.contains(i+1),let gap = contactApproachGap(beats[i+1]),
                   ["走近","靠近","相向而行"].contains(where:phrase.contains),
                   !["不走近","不靠近","不用走近","不用靠近","拒绝靠近"].contains(where:phrase.contains),
                   walkingDirection(phrase)==nil,
                   Set(actors+namedGroup).count==2 || group || phrase.contains("互相") || phrase.contains("相互"),
                   moves.allSatisfy({ $0=="静候" || $0=="表情" }),
                   let close = contactApproachPositions(positions,gap:gap) {
                    let before = positions
                    positions = close
                    moves = before.indices.map { before[$0]==close[$0] ? "静候" : "前行" }
                    continue
                }
                if requestsEmbrace(phrase) {
                    guard i>0,n==2,Set(actors+namedGroup).count==2 || group || phrase.contains("互相") || phrase.contains("相互"),
                          moves.allSatisfy({ $0=="静候" || $0=="表情" }),
                          !["行走","前行","走近","跑"].contains(where:phrase.contains) else {
                        throw DirectionFailure("拥抱需要明确两位演员、前镜走近就位，拥抱与行走分镜。")
                    }
                    moves = ["拥抱","拥抱"]
                    continue
                }
                if requestsSharedPushPull(phrase) {
                    guard i>0,n==2,Set(actors+namedGroup).count==2 || group || phrase.contains("共同") || phrase.contains("合力") || phrase.contains("双人"),
                          moves.allSatisfy({ $0=="静候" || $0=="表情" }),
                          !["行走","前行","搬走","抬起","搬到"].contains(where:phrase.contains) else {
                        throw DirectionFailure("共同推拉需要两位演员前镜就位，原地来回推拉箱子；其他移动请分镜。")
                    }
                    moves = ["共同推拉","共同推拉"]
                    continue
                }
                if requestsSharedCarry(phrase) {
                    guard i>0,n == 2,Set(actors+namedGroup).count == 2 || group || phrase.contains("共同") || phrase.contains("合力"),
                          moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                          let direction = walkingDirection(phrase) else {
                        throw DirectionFailure("共同搬运需要前镜就位，并明确两位演员一起搬运箱子向左或向右。")
                    }
                    let before = positions
                    moveFormation(&positions,actors:[0,1],displacement:direction*(requestsSharedCarryCut(brief) ? 2 : 5))
                    guard positions != before else { throw DirectionFailure("共同搬运方向没有剩余舞台空间。") }
                    moves = ["共同搬运","共同搬运"]
                    continue
                }
                if requestsSharedLift(phrase) {
                    guard i>0,n == 2,Set(actors+namedGroup).count == 2 || group || phrase.contains("共同") || phrase.contains("合力"),
                          moves.allSatisfy({ $0 == "静候" || $0 == "表情" }),
                          walkingDirection(phrase) == nil,
                          !["行走","搬走","前行","搬到"].contains(where:phrase.contains) else {
                        throw DirectionFailure("共同抬举需要两位演员原地抬起箱子，请将行走或其他动作另写一镜。")
                    }
                    moves = ["共同抬举","共同抬举"]
                    continue
                }
                if phrase.contains("握手") {
                    guard requestsHandshake(phrase) else { continue }
                    guard i>0,n == 2,Set(actors+namedGroup).count == 2 || group || phrase.contains("互相") || phrase.contains("相互") else {
                        throw DirectionFailure("请明确两位握手演员，例如林舟与阿洛握手。")
                    }
                    guard moves.allSatisfy({ $0 == "静候" || $0 == "表情" }) else {
                        throw DirectionFailure("请将握手与走近或其他动作分成独立镜头。")
                    }
                    moves = ["握手","握手"]
                    continue
                }
                if phrase.contains("抛给") || phrase.contains("扔给") {
                    guard actors.count == 2 else { throw DirectionFailure("请同时写明两位角色，例如小狐狸把星星抛给小兔。") }
                    moves[actors[0]] = "抛出"; moves[actors[1]] = "接住"
                    subject = actors[1]
                    continue
                }
                if let holding = ["拿着","握着","捧着","提着","抱着","手持","带着"].compactMap({ phrase.range(of:$0) }).min(by:{ $0.lowerBound < $1.lowerBound }) {
                    let object = phrase[holding.upperBound...]
                    let props = PropFactory.names.filter { PropFactory.labels[$0].map(object.contains) ?? false }
                    if !props.isEmpty {
                        guard targets.count == 1, props.count == 1 else {
                            throw DirectionFailure("每镜只指定一位持有人和一种道具，例如小狐狸拿着星星向右走。")
                        }
                        let actor = targets[0], prop = props[0]
                        if let old = carry, old.actor != actor || old.prop != prop {
                            throw DirectionFailure("请将两个不同的道具携带动作分开写。")
                        }
                        carry = (actor,prop)
                    }
                }
                let walk = ["走","跑","奔","前行","靠近","追","散步","迈步","walk","run"].contains(where:phrase.contains)
                let wave = wantsWave(phrase)
                if walk && wave { verb = "前行挥手" }
                else if wave { verb = "挥手" }
                else if phrase.contains("点头") { verb = "点头" }
                else if phrase.contains("摇头") { verb = "摇头" }
                else if phrase.contains("鞠躬") || phrase.contains("弯腰") { verb = "鞠躬" }
                else if phrase.contains("跳") || phrase.contains("跃") { verb = "扑跃" }
                else if phrase.contains("躲") || phrase.contains("闪避") { verb = "闪避" }
                else if phrase.contains("蹲") || phrase.contains("蓄力") { verb = "蓄力" }
                else if phrase.contains("回头") || phrase.contains("回望") { verb = "回望" }
                else if phrase.contains("退场") || phrase.contains("离开") { verb = "退场" }
                else if walk { verb = "前行" }
                else if phrase.contains("开口") { verb = "点头" }
                else if expressionWords.contains(where:phrase.contains) { verb = "表情" }
                else { continue }
                let direction = walkingDirection(phrase)
                let traveling = DirectorBoard.isWalk(verb) || verb == "扑跃"
                func combined(_ a:Int) -> String {
                    if (verb == "挥手" && ["前行","前行挥手"].contains(moves[a])) ||
                        (verb == "前行" && moves[a] == "挥手") { return "前行挥手" }
                    return verb
                }
                let distance = verb == "扑跃" ? 8 : phrase.contains("跑") ? 24 : 15
                if traveling && targets.count > 1, let direction {
                    // An explicit direction applies to all named performers,
                    // but never the stationary third actor.
                    for a in targets { moves[a] = combined(a) }
                    moveFormation(&positions,actors:targets,displacement:direction*distance)
                    continue
                }
                for a in targets {
                    if (phrase.contains("开口") || verb == "表情") && moves[a] != "静候" { continue }
                    moves[a] = combined(a)
                    guard traveling else { continue }
                    let sign = direction ?? (a == 0 ? 1 : -1) * (verb == "退场" ? -1 : 1)
                    let lo = a == 0 ? 12 : positions[a-1]+25
                    let hi = a == n-1 ? 88 : positions[a+1]-25
                    positions[a] = min(hi,max(lo,positions[a]+sign*distance))
                }
            }
            let action = moves[subject]
            let lens:String
            if moves.contains("共同搬运") && requestsSharedCarryCut(brief) {
                lens = shots.last?.moves == ["共同搬运","共同搬运"] ? "双人" : "全景"
            }
            else if moves.contains("握手") || moves.contains("共同抬举") || moves.contains("共同搬运") || moves.contains("共同推拉") || moves.contains("拥抱") { lens = "全景" }
            else if moves.contains("抛出") || lensText.contains("全景") || i == 0 { lens = "全景" }
            else if lensText.contains("推近") || lensText.contains("推进") { lens = "推进" }
            else if lensText.contains("双人") { lens = "双人" }
            else if lensText.contains("拉远") || (i == beats.count-1 && !lensText.contains("特写")) { lens = "拉远" }
            else if !lensText.contains("特写") && moves.filter({ $0 != "静候" }).count > 1 {
                // A shared performance should not cut to just the first
                // speaker by default. With three actors keep a wide stage.
                lens = n == 2 ? "双人" : "全景"
            }
            else if lensText.contains("特写") || ["挥手","点头","摇头","回望","鞠躬","表情"].contains(action) {
                lens = subject == 0 ? "主角" : subject == n-1 ? "对手" : "中间角色"
            } else { lens = n == 2 ? "双人" : "推进" }
            let weight = beat.contains("开口") ? 6 : action == "扑跃" ? 2 : DirectorBoard.isWalk(action) ? 5 : 3
            let prop = moves.contains("共同抬举") || moves.contains("共同搬运") || moves.contains("共同推拉") ? "crate" : carry?.prop ?? PropFactory.names.first { prop in
                guard let label = PropFactory.labels[prop] else { return false }
                return beat.contains(label)
            }
            if moves.contains("抛出") || moves.contains("接住") {
                guard prop != nil, moves.filter({ $0 == "抛出" }).count == 1, moves.filter({ $0 == "接住" }).count == 1 else {
                    throw DirectionFailure("请把一次抛接写成独立的一句，并指定内置道具，例如小狐狸把星星抛给小兔。")
                }
            }
            shots.append(.init(beat:String(beat.prefix(90)),lens:lens,moves:moves,end:positions,weight:weight,prop:prop,carry:carry?.actor))
        }
        if !shots.contains(where:{ $0.carry != nil || $0.moves.contains(where:{ $0 != "静候" }) }) {
            throw DirectionFailure("未识别到可表演的动作。请写明走、跑、跳、挥手、点头、摇头、鞠躬或回望，或使用云端分镜。")
        }
        return shots
    }

    /// The same resolver drives local preflight and the final render. Until a
    /// place is actually named or recognized, nil means that the director's
    /// opening setting is still unknown. Never invent a location to test it.
    private static func locationTrack(_ authored:[String], inferLegacyThemes:Bool = true) throws -> [String?] {
        guard !authored.isEmpty else { throw DirectionFailure("请写明剧情内容。") }
        var last:String?
        var result = [String?]()
        for beat in authored {
            let malformed = DirectionFailure("每镜只写一个完整场景，例如【灯塔湾】。")
            if let open = beat.firstIndex(of:"【") {
                guard let close = beat.firstIndex(of:"】"), open < close,
                      !beat[beat.index(after:open)...].contains("【"),
                      !beat[beat.index(after:close)...].contains("】") else {
                    throw malformed
                }
                let name = String(beat[beat.index(after:open)..<close])
                guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, name.count <= 48,
                      name.rangeOfCharacter(from:.controlCharacters) == nil else { throw malformed }
                last = name
            } else if beat.contains("】") { throw malformed }
            else if inferLegacyThemes, let match = DirectorBoard.settings.first(where:beat.contains) {
                last = match
            } else if inferLegacyThemes, let theme = SceneComposer.theme(matching:beat) { last = theme.name }
            result.append(last)
        }
        // Coverage inherits the real first/last beat, never a model-invented set.
        if authored.count == 1 { return Array(repeating:result[0],count:3) }
        if authored.count == 2 { return result + [result[1]] }
        return result
    }

    private static let tooManySets = DirectionFailure("单片最多使用六套不同布景。")
    private static let tooManyPlates = DirectionFailure("背景素材多于分镜，无法按镜头完整分配。请减少背景素材或增加分镜。")
    private static let missingPlateLabel = DirectionFailure("多场景使用附件背景时，请在首镜和每次转场、切回时写明【场景名】，例如【森林】和【灯塔湾】。")

    /// Call only on the parsed, dialogue-free script. A director can repair
    /// a board, not an invalid local label or a missing attachment. Report
    /// those before requesting a storyboard, not in the model retry loop.
    static func preflightLocations(_ brief:String, backdropCount:Int) throws {
        guard let body = storyBody(brief) else { return }
        let track = try locationTrack(storyBeats(body))
        let known = track.compactMap { $0 }
        let distinct = Set(known).count
        guard distinct <= 6 else { throw tooManySets }
        guard backdropCount > 0 else { return }
        guard backdropCount <= track.count else { throw tooManyPlates }
        if known.count != track.count {
            // With two or more known sets an unlabeled first scene can never
            // satisfy the explicit multi-set binding rule. With zero or one,
            // a director may still choose the same set: recheck after planning.
            guard distinct <= 1 else { throw missingPlateLabel }
            return
        }
        _ = try plateAssignments(brief,locations:known,count:backdropCount)
    }

    static func locations(_ brief:String, board:DirectorBoard) throws -> [String] {
        var last = board.setting
        let planned = board.shots.map { shot -> String in
            if let name = shot.location { last = name }
            return last
        }
        guard let body = storyBody(brief) else {
            guard Set(planned).count <= 6 else { throw tooManySets }
            return planned
        }
        let authored = storyBeats(body)
        guard !authored.isEmpty,board.shots.count == shotBeatAlignment(authored).count else {
            throw DirectionFailure("分镜与原文句数不一致，无法对齐场景。")
        }
        let authoredTrack = try locationTrack(authored,inferLegacyThemes:!board.shots.contains { $0.location != nil })
        let result = zip(authoredTrack,planned).map { pair in pair.0 ?? pair.1 }
        guard Set(result).count <= 6 else { throw tooManySets }
        return result
    }

    /// A single set keeps the existing, cut-aligned time split. For multiple
    /// sets a shot owns the plate for its named location, not the nth upload
    /// per cut. Never let a model's setting or a keyword in prose silently
    /// decide which reference to show. Call with the dialogue-free script.
    static func plateAssignments(_ brief:String, locations:[String], count:Int) throws -> [Int] {
        guard count > 0 else { return [] }
        guard count <= locations.count else { throw tooManyPlates }
        let distinct = Set(locations).count
        guard distinct > 1 else { return [] }
        guard distinct == count else {
            throw DirectionFailure("剧情有 \(distinct) 个不同场景，已附 \(count) 份背景。请按场景首次出现的顺序各附一份背景，或移除全部背景由 AI 绘制原创布景。")
        }
        let beats = shotBeatAlignment(storyBeats(storyBody(brief) ?? ""))
        guard beats.count == locations.count else { throw DirectionFailure("背景分配与剧情镜头数不一致。") }
        var order = [String:Int](), result = [Int]()
        for (i,name) in locations.enumerated() {
            if i == 0 || name != locations[i-1] {
                guard beats[i]?.contains("【\(name)】") == true else {
                    throw missingPlateLabel
                }
            }
            let index = order[name] ?? order.count
            order[name] = index
            result.append(index)
        }
        return result
    }

    static func ambienceKind(_ place:String) -> AudioArrangement.Score.Kind? {
        switch place {
        case "海边日落","灯塔湾": return .surf
        case "雨夜街道","赛博朋克": return .rain
        default: return nil
        }
    }

    static func atmosphere(_ places:[String], cuts:[Range<Int>], includeSingle:Bool = false, into mix:inout AudioArrangement) {
        guard (includeSingle || Set(places).count > 1), places.count == cuts.count else { return }
        var start = 0
        while start < places.count {
            var end = start+1
            while end < places.count && places[end] == places[start] { end += 1 }
            if let kind = ambienceKind(places[start]) {
                let frames = cuts[end-1].upperBound-cuts[start].lowerBound
                let score = AudioArrangement.Score(kind:kind,bpm:72,root:48,frames:frames*2000,duck:0.65)
                mix.clips.append(score.makeClip(start:Double(cuts[start].lowerBound)/24,gain:0.22,pan:0))
            }
            start = end
        }
    }

    static func setting(_ text:String) -> String {
        if let scene = SceneComposer.theme(matching:text) { return scene.name }
        if ["雨","rain"].contains(where:text.contains) { return "雨夜街道" }
        if ["雪","snow"].contains(where:text.contains) { return "雪原" }
        if ["海","beach"].contains(where:text.contains) { return "海边日落" }
        if ["夜","月","night","moon"].contains(where:text.contains) { return "月夜山谷" }
        if ["晨","雾","fog"].contains(where:text.contains) { return "晨雾松岭" }
        return "暮色竹林"
    }

    static func cast(_ brief:String) -> [String] {
        let text = brief.lowercased().replacingOccurrences(of:"熊猫",with:"").replacingOccurrences(of:"猫头鹰",with:"")
        let aliases:[(String,[String])] = [
            ("小狐狸",["狐狸","小狐","fox"]), ("小兔",["兔","rabbit","bunny"]),
            ("小猫",["猫","kitten","cat"]), ("机器人",["机器人","robot"])
        ]
        var names:[(String,String.Index)] = []
        for (name, words) in aliases {
            let hits = words.compactMap { word -> String.Index? in
                let pattern = word.allSatisfy(\.isASCII) ? #"\b"# + word + #"s?\b"# : word
                guard let r = text.range(of:pattern,options:.regularExpression) else { return nil }
                let left = String(text[..<r.lowerBound].suffix(8))
                guard left.range(of:#"(不要|不是|别用|禁止|不画|不要用|不需要|no |not )小?$"#,options:.regularExpression) == nil else { return nil }
                return r.lowerBound
            }
            if let first = hits.min() { names.append((name,first)) }
        }
        return names.sorted { $0.1 < $1.1 }.map(\.0)
    }

    static func local(_ brief:String, actorIDs:[UUID], hasBackdrop:Bool) throws -> Script {
        let s = brief.lowercased()
        let legend = DirectorRequest.legend(s)
        if FilmWalkMatch.hasRequest(brief), legend || requestsEmptyStage(brief) {
            throw DirectionFailure("行走接切只用于有可验证侧身走姿的内置角色，不能用于空镜或武松打虎的内置表演。")
        }
        if legend {
            guard actorIDs.count <= 2 else { throw DirectionFailure("武松与猛虎需要两位演员，请至多放入两份角色素材。") }
            let sources = (0..<2).map { i -> DirectorStage.Source in
                if actorIDs.indices.contains(i) { return .branch(actorIDs[i]) }
                return .drawing(i == 0 ? DirectorArt.hero : DirectorArt.tiger)
            }
            var board = DirectorBoard.legend
            board.setting = setting(s)
            return Script(board:board, sources:sources)
        }

        let known = actorIDs.isEmpty && requestsEmptyStage(brief) ? [] : cast(brief)
        let n = max(known.count,actorIDs.count)
        guard n <= 3 else { throw DirectionFailure("这一版最多三位演员，请减少角色后重试。") }
        let scenic = n == 0
        let title = storyBody(brief).flatMap { storyBeats($0).first }.map(setting) ?? setting(s)
        if scenic && !hasBackdrop {
            let landscape = ["空镜","风景","场景漫游","无人","景色","风光","延时摄影","landscape","scenery","timelapse"].contains(where:s.contains)
            guard landscape || requestsEmptyStage(brief) else {
                throw DirectionFailure("本地能让小狐狸、小猫、兔子、机器人或你上传的角色动起来。要按自由故事绘制其他人物，请在设置里选云端模型。")
            }
        }
        let names = (0..<n).map { known.indices.contains($0) ? known[$0] : "角色 \($0+1)" }
        let roles = names.enumerated().map { i, name in
            DirectorBoard.Role(name:name,design:actorIDs.indices.contains(i) ? "本机素材" : "侧面分层原画")
        }
        let sources = names.enumerated().map { i, name -> DirectorStage.Source in
            if actorIDs.indices.contains(i) { return .branch(actorIDs[i]) }
            let parts = FilmAgentArt.character(name)
            return .profile(i == 0 ? parts : parts.map { $0.lookingLeft() }, facing:i == 0 ? 1 : -1)
        }
        let reverse = n == 1 && walkingDirection(s) == -1
        let walkingMove = n == 1 && wantsWave(s) &&
            ["走","跑","奔","前行","散步","迈步","walk","run"].contains(where:s.contains) ? "前行挥手" : "前行"
        let end:[Int] = n == 1 ? [reverse ? 14 : 63] : n == 2 ? [37,65] : n == 3 ? [25,50,75] : []
        let near:[Int] = n == 1 ? [reverse ? 26 : 44] : n == 2 ? [30,74] : n == 3 ? [21,50,79] : []
        let leap = ["跳","跃","飞起","jump","leap"].contains(where:s.contains)
        let fast = ["跑","追","奔","run","chase"].contains(where:s.contains)
        let prop = PropFactory.names.first { item in
            if let label = PropFactory.labels[item], s.contains(label) { return true }
            return s.range(of:#"\b"# + item + #"s?\b"#,options:.regularExpression) != nil
        } ?? (s.contains("星") ? "star" : nil)
        let lens = n > 1 ? "双人" : "主角"
        let shots:[DirectorBoard.Shot] = [
            .init(beat:scenic ? "远景初现" : walkingMove == "前行挥手" ? "边走边挥手" : "循光入画", lens:"全景",
                  moves:Array(repeating:walkingMove,count:n),end:near,weight:4),
            .init(beat:scenic ? "缓缓靠近" : "停步，发现微光", lens:scenic ? "推进" : lens,
                  moves:(0..<n).map { $0 == 0 && leap ? "蓄力" : "回望" },end:near,weight:2,prop:prop),
            .init(beat:scenic ? "光影掠过" : leap ? "纵身一跃" : fast ? "追向远方" : "再向前几步",lens:"推进",
                  moves:(0..<n).map { $0 == 0 && leap ? "扑跃" : walkingMove },end:end,weight:fast ? 2 : 4,prop:prop),
            .init(beat:scenic ? "余韵" : "回身，目送",lens:"拉远",moves:Array(repeating:"回望",count:n),end:end,weight:3)
        ]
        let movie = names.first.map { $0 + " · " + (hasBackdrop ? "相遇" : title) } ?? (hasBackdrop ? "镜里时光" : title)
        let directed = try paragraphShots(brief,names:names)
        let board = DirectorBoard(title:movie,setting:title,cast:roles,shots:directed ?? shots)
        if !scenic { _ = try board.checked(brief:brief) }
        return Script(board:board,sources:sources,scenic:scenic)
    }

    /// A camera-only film is deliberately actor-free. A reference plate is inserted
    /// by the attachment transaction after this stage, never hidden behind scenery.
    static func scenic(_ board:DirectorBoard,seconds:Int,hasBackdrop:Bool,brief:String = "") throws -> Project {
        try board.validateClock(seconds)
        var p = base(board,seconds:seconds,scenery:false)
        if !hasBackdrop {
            try DirectorStage.stageLocations(locations(brief,board:board),cuts:board.cuts(seconds),
                                             cinematic:cinematicSet(brief),in:&p)
        }
        let points:[(Double,Double,Double)] = [
            (960,540,1),(925,524,1.10),(1004,511,1.22),(1032,546,1.16),(960,540,1)
        ]
        let cuts = board.cuts(seconds)
        for i in cuts.indices {
            let t = Double(cuts[i].lowerBound)/24
            p.markers?.append(Marker(time:t,name:"\(i+1) · \(board.shots[i].beat)",colorHex:"#FAB956"))
        }
        for i in 0...cuts.count {
            let point = points[i == cuts.count ? 4 : i % 4]
            let t = i == cuts.count ? p.duration : Double(cuts[i].lowerBound)/24
            p.camera.x.setKey(time:t,value:point.0)
            p.camera.y.setKey(time:t,value:point.1)
            p.camera.zoom.setKey(time:t,value:point.2)
        }
        try ProjectFile.validate(p)
        return p
    }

    static func base(_ board:DirectorBoard, seconds:Int, scenery:Bool) -> Project {
        var p = Project(name:board.title)
        p.canvasWidth = 1920; p.canvasHeight = 1080; p.fps = 24
        p.duration = Double(seconds); p.camera.useTrackCenter = true
        p.backgroundHex = "#192536"; p.transparentBackground = false; p.loop = false; p.markers = []
        if scenery { DirectorStage.scenery(board.setting,&p) }
        return p
    }
}

private enum FilmAgentArt {
    /// Side-on cutouts, feet at y=0. All parts remain normal named vector layers;
    /// the second and third actor mirror both the art and each articulation pivot.
    static func character(_ name:String) -> [DirectorPart] {
        let robot = name == "机器人", fox = name == "小狐狸", rabbit = name == "小兔"
        let fur = robot ? "A1BFD0" : fox ? "D96B32" : rabbit ? "EAD8BC" : "657F91"
        let light = robot ? "E3F5EF" : fox ? "FFAD55" : rabbit ? "FFF3DA" : "A4BCC6"
        let shade = robot ? "456677" : fox ? "923D2D" : rabbit ? "A78372" : "35475D"
        let scarf = robot ? "FFC059" : "E8543B"
        var parts:[DirectorPart] = []
        if !robot && !rabbit {
            parts.append(DirectorPart("尾",-48,-154, fox ? """
            58313A M-36 -159 Q-85 -106 -146 -177 Q-211 -257 -286 -216 Q-264 -77 -159 -70 Q-73 -52 -36 -142 Z
            D9592B M-43 -154 Q-93 -100 -149 -173 Q-189 -225 -279 -214 Q-227 -83 -150 -85 Q-74 -79 -43 -154 Z
            FAA442 M-97 -144 Q-128 -138 -159 -188 Q-211 -230 -281 -214 Q-196 -209 -163 -153 Q-130 -121 -97 -144 Z
            FFF0CF M-286 -216 Q-246 -238 -200 -211 L-212 -196 L-180 -184 L-194 -157 L-173 -141 L-222 -118 Q-266 -157 -286 -216 Z
            """ : """
            293E51 M-58 -146 C-194 -81 -255 -162 -213 -251 Q-201 -268 -183 -261 C-162 -248 -206 -190 -172 -164 Q-130 -135 -56 -176 Z
            7D9AAD M-70 -147 Q-240 -87 -207 -244 Q-197 -271 -184 -256 Q-211 -156 -136 -148 L-57 -168 Z
            F9DFC5 M-211 -251 Q-198 -272 -183 -261 Q-175 -251 -187 -226 L-216 -238 Z
            """))
        }
        parts.append(DirectorPart("远腿",19,-155,"""
        132B3D M-12 -177 L52 -174 L52 -37 Q116 -30 108 -2 L13 -2 L-17 -129 Z
        385069 M14 -157 L43 -151 L43 -41 L17 -36 Z
        9B704E M19 -31 Q84 -39 95 -13 L20 -12 Z
        """))
        parts.append(DirectorPart("远臂",40,-265,"""
        203D50 M25 -290 Q78 -302 81 -247 L93 -157 L56 -148 L18 -263 Z
        \(shade) M89 -176 Q123 -128 85 -118 Q60 -123 58 -163 Z
        """))
        parts.append(DirectorPart("躯干",0,-171,"""
        153345 M-61 -302 Q22 -354 72 -278 L90 -149 Q23 -103 -87 -135 L-66 -241 Z
        236070 M-57 -299 Q11 -331 60 -277 L81 -157 Q10 -126 -72 -147 L-49 -241 Z
        3A91A0 M-24 -303 Q30 -286 35 -173 L77 -163 L55 -283 Z
        A2DDCE M43 -281 L59 -265 L72 -184 L62 -191 Z
        132D3A M-96 -279 Q-68 -299 -41 -274 L-48 -168 L-119 -173 L-114 -258 Z
        9B422B M-105 -269 L-51 -270 L-52 -177 L-113 -182 Z
        DC8841 M-111 -266 L-59 -268 L-62 -225 L-112 -224 Z
        F9D483 M-89 -237 L-79 -237 L-80 -217 L-91 -217 Z
        A85529 M-62 -285 Q-35 -344 21 -277 L10 -271 Q-29 -322 -54 -264 Z
        153945 M15 -237 L53 -239 L56 -203 L24 -202 Z
        5EB1AA M21 -235 L53 -236 L48 -222 L30 -221 Z
        """))
        parts.append(DirectorPart("近腿",-24,-152,"""
        14283C M-58 -153 Q-32 -189 1 -152 L-4 -39 Q54 -36 53 -3 L-53 -2 L-63 -88 Z
        336178 M-53 -146 Q-27 -171 -5 -145 L-12 -42 L-48 -42 Z
        638B93 M-22 -77 L-16 -125 L-10 -138 L-12 -58 L-47 -55 Z
        A55D37 M-55 -49 L-9 -45 Q-6 -30 20 -30 Q41 -29 48 -13 L-50 -13 Z
        F6AF5B M-25 -35 Q38 -37 39 -17 L-10 -27 Z
        DB893C M-53 -55 L-8 -52 L-10 -41 L-53 -43 Z
        F8D98E M-45 -43 L-32 -43 L-34 -32 L-46 -32 Z
        """))
        let head:String
        if robot {
            head = """
            1C4153 M-100 -418 Q-87 -478 -3 -488 L97 -463 Q145 -445 145 -390 L133 -337 Q107 -284 42 -287 L-32 -293 Q-106 -302 -100 -418 Z
            9AC4C5 M-91 -417 Q-80 -473 -1 -477 L81 -458 Q118 -448 124 -416 L109 -335 Q88 -303 12 -303 Q-106 -292 -91 -417 Z
            E3FCF3 M-71 -443 Q-3 -504 107 -440 L94 -419 Q-48 -446 -71 -443 Z
            1C3C4A M24 -433 Q87 -440 139 -416 L136 -363 Q105 -318 21 -339 Q-3 -391 24 -433 Z
            0F2334 M43 -422 L124 -414 L126 -374 Q120 -343 42 -353 Q21 -387 43 -422 Z
            9FFCE7 M72 -401 Q90 -411 91 -388 Q93 -361 78 -365 Q65 -368 72 -401 Z
            F6E09A M111 -395 Q119 -401 120 -384 Q120 -366 111 -373 Z
            294C61 M-99 -408 L-42 -413 L-26 -375 L-47 -339 L-95 -349 Z
            F4AC4D M-85 -399 L-51 -401 L-42 -374 L-57 -355 L-92 -366 Z
            FFE09D M-67 -391 L-54 -389 L-57 -372 L-76 -375 Z
            405D71 M-55 -462 L-77 -529 L-68 -530 L-41 -462 Z
            F9A34F M-88 -528 Q-88 -552 -67 -545 Q-50 -528 -68 -519 Q-83 -514 -88 -528 Z
            """
        } else {
            let ears = rabbit ? """
            \(shade) M-75 -420 C-186 -606 -95 -638 -22 -437 Q-21 -439 15 -421 Z
            \(fur) M-26 -407 C-76 -630 35 -626 33 -430 Z
            F29C7E M-19 -414 C-43 -599 18 -578 19 -426 Z
            """ : """
            \(shade) M-84 -404 L-85 -505 Q-56 -513 11 -439 L74 -487 L91 -398 Z
            \(light) M-72 -411 L-77 -497 Q-38 -477 -7 -428 Z
            783C37 M-60 -433 L-67 -475 L-26 -442 Z
            \(fur) M38 -430 L75 -481 L85 -421 Z
            """
            head = ears + "\n" + """
            \(shade) M-79 -425 Q4 -478 90 -415 L118 -382 L152 -356 Q119 -283 9 -282 Q-99 -292 -108 -369 Z
            \(fur) M-77 -423 Q5 -467 83 -411 L122 -369 L143 -355 Q90 -310 45 -301 Q-69 -292 -98 -365 Z
            \(light) M-58 -425 Q12 -466 79 -414 Q26 -434 -26 -409 L-51 -358 Z
            FDEAC3 M-75 -344 Q-13 -344 9 -371 Q45 -372 78 -366 Q117 -350 144 -359 Q108 -290 30 -298 Q-51 -302 -75 -344 Z
            252638 M124 -362 Q142 -376 155 -359 L142 -344 Z
            392B32 M36 -389 Q59 -415 80 -391 L72 -368 Q45 -369 36 -389 Z
            121D30 M46 -388 Q52 -402 72 -389 L65 -373 L51 -374 Z
            FFF5D9 M52 -389 L59 -391 L61 -382 L53 -381 Z
            522D31 M35 -405 Q62 -429 85 -405 Q63 -415 35 -405 Z
            BD7045 M1 -359 L21 -356 L9 -347 L-9 -354 Z
            7E3A32 M81 -332 Q109 -319 133 -347 Q116 -317 81 -332 Z
            """
        }
        parts.append(DirectorPart("头",4,-312,head))
        parts.append(DirectorPart("衣带",-52,-297,"""
        862E2D M-58 -302 Q-142 -319 -197 -295 Q-156 -261 -98 -284 L-184 -235 Q-104 -206 -49 -289 Z
        \(scarf) M-47 -304 Q-109 -324 -183 -296 Q-130 -268 -58 -290 Z
        F79D54 M-59 -297 Q-119 -310 -182 -293 Q-133 -319 -59 -306 Z
        """))
        parts.append(DirectorPart("近臂",-27,-255,"""
        163344 M-61 -277 Q-26 -311 7 -275 L17 -178 L38 -148 L-19 -133 L-65 -219 Z
        287788 M-55 -269 Q-30 -294 1 -270 L8 -182 L-25 -171 L-56 -221 Z
        52AFB2 M-24 -282 Q-1 -250 1 -215 L7 -183 L-9 -181 L-16 -231 Z
        E3C178 M-30 -179 L14 -192 L19 -175 L-25 -162 Z
        \(fur) M-20 -157 L21 -172 Q51 -150 42 -127 Q23 -108 0 -124 Z
        \(light) M19 -164 Q48 -149 37 -136 L11 -152 Z
        """))
        parts.append(DirectorPart("围巾",4,-294,"""
        962D28 M-80 -317 Q-24 -290 75 -310 L68 -276 Q-12 -246 -91 -295 Z
        \(scarf) M-76 -318 Q14 -289 81 -312 L77 -295 Q-6 -265 -86 -303 Z
        FCBF66 M-61 -306 Q4 -290 76 -306 L70 -301 Q16 -283 -57 -301 Z
        """))
        return parts
    }
}
