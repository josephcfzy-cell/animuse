import Foundation

/// A match on action shares one performance clock across an edit. A board
/// cannot enable it: the author must specify it in the actual next story beat.
enum FilmActionMatch {
    enum Gesture: String, CaseIterable {
        case wave = "挥手", nod = "点头", shake = "摇头", bow = "鞠躬"
    }
    struct Pair {
        let incoming: Int
        let actor: Int
        let gesture: Gesture
        let start: Int
        let last: Int

        func phase(_ frame:Int) -> Double {
            Double(frame-start)/Double(last-start)
        }
    }

    private static func requested(_ beat:String) -> Bool {
        let b = beat.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"^\d{1,2}\s*秒\s*[，,]\s*"#,with:"",options:.regularExpression)
        func cue(_ text:String) -> Bool {
            text == "动作接切" || text.hasPrefix("动作接切，") || text.hasPrefix("动作接切,") || text.hasPrefix("动作接切【")
        }
        if cue(b) { return true }
        if b.hasPrefix("【"), let close = b.firstIndex(of:"】") {
            return cue(b[b.index(after:close)...].trimmingCharacters(in:.whitespacesAndNewlines))
        }
        return false
    }

    static func hasRequest(_ brief:String) -> Bool {
        FilmAgentStory.storyBody(brief).map { FilmAgentStory.storyBeats($0).contains(where:requested) } ?? false
    }

    /// Use exactly the authored pair indices consumed by pairs(_:brief:seconds:staging:).
    /// An invalid first marker still fails in pairs, never reassign it to a later beat.
    static func reservedShots(_ brief:String) -> Set<Int> {
        guard let body = FilmAgentStory.storyBody(brief) else { return [] }
        var result = Set<Int>()
        for (i,beat) in FilmAgentStory.storyBeats(body).enumerated() where requested(beat) {
            result.insert(i)
            if i > 0 { result.insert(i-1) }
        }
        return result
    }

    private struct Mark: Equatable {
        let actor: Int
        let gesture: Gesture
    }

    /// Do not assign a gesture from a pronoun, infer which of several
    /// named actors acts, or override an expressly moving performance.
    private static func marks(_ beat:String, names:[String]) -> [Mark] {
        var text = beat
        if let open = text.firstIndex(of:"【"), let close = text[open...].firstIndex(of:"】") {
            text.removeSubrange(open...close)
        }
        return text.components(separatedBy:CharacterSet(charactersIn:"，,、")).compactMap { phrase in
            guard !["没有","不再","不要","并未","不是","不挥手","不点头","不摇头","不鞠躬",
                     "走","跑","跳","跃","离开","抛","扔","退场","扑","闪避","前行"].contains(where:phrase.contains)
            else { return nil }
            let actions = Gesture.allCases.filter { phrase.contains($0.rawValue) }
            guard actions.count == 1, let gesture = actions.first,
                  let verb = phrase.range(of:gesture.rawValue) else { return nil }
            let local = Set(FilmAgentStory.cast(phrase))
            let named = names.indices.filter { phrase.contains(names[$0]) || local.contains(names[$0]) }
            guard named.count == 1, let actor = named.first, let subject = phrase.range(of:names[actor]),
                  subject.lowerBound < verb.lowerBound else { return nil }
            return Mark(actor:actor,gesture:gesture)
        }
    }

    static func pairs(_ board:DirectorBoard,brief:String,seconds:Int,staging:[FilmSceneContinuity.Staging]) throws -> [Pair] {
        guard board.novelLayout != true,hasRequest(brief), let body = FilmAgentStory.storyBody(brief) else { return [] }
        let beats = FilmAgentStory.storyBeats(body)
        let cuts = board.cuts(seconds)
        guard cuts.count == staging.count, beats.count <= cuts.count else {
            throw DirectionFailure("动作接切与原文镜头数不一致。")
        }
        var occupied = Set<Int>(), pairs = [Pair]()
        let names = board.cast.map(\.name)
        for (i,beat) in beats.enumerated() where requested(beat) {
            try Task.checkCancellation()
            guard i > 0, !occupied.contains(i-1), !occupied.contains(i) else {
                throw DirectionFailure("镜 \(i+1) 要接动作：请先用一个独立镜头开始动作，每次只接前一镜。")
            }
            let previous = marks(beats[i-1],names:names)
            let candidates = marks(beat,names:names).filter { mark in
                previous.filter { $0 == mark }.count == 1 &&
                board.shots[i-1].moves[mark.actor] == mark.gesture.rawValue &&
                board.shots[i].moves[mark.actor] == mark.gesture.rawValue
            }
            // A separate reaction in only one shot remains independent.
            // If two actors both match, don't assume which performance to time.
            guard candidates.count == 1, let mark = candidates.first else {
                throw DirectionFailure("镜 \(i+1) 要接动作：前后镜请写同一位演员和同一个挥手、点头、摇头或鞠躬。")
            }
            let first = staging[i-1], second = staging[i]
            guard first.start[mark.actor] == first.end[mark.actor],
                  second.start[mark.actor] == second.end[mark.actor],
                  first.end[mark.actor] == second.start[mark.actor], second.recalled == nil else {
                throw DirectionFailure("镜 \(i+1) 的动作接切要求演员原地表演，不能同时改变画面站位。")
            }
            occupied.formUnion([i-1,i])
            pairs.append(.init(incoming:i,actor:mark.actor,gesture:mark.gesture,
                               start:cuts[i-1].lowerBound,last:cuts[i].upperBound-1))
        }
        return pairs
    }
}

/// A single, free hand can settle on the following shot. This is the
/// recovery of one greeting. Explicit 动作接切 keeps its own clock.
/// Both the story and the two picture beats must describe it in order.
struct FilmWaveRelease {
    let incoming:Int
    let cue:DirectorBoard.GestureTiming
    let lift:ClosedRange<Int>
    let settle:ClosedRange<Int>

    private static func actions(_ text:String) -> (wave:Bool,lower:Bool) {
        guard text.contains("挥") || text.contains("手") || text.contains("胳膊") else { return (false,false) }
        guard text.range(of:#"[“”「」『』\"‘’]|不(?!减)|没|未(?!减)|别再|禁止|拒绝|并非|似乎|仿佛|想要|打算|始终|一直举|已经|早已|切回|转场|闪回"#,
                         options:.regularExpression)==nil else { return (false,false) }
        let wave=text.range(of:#"挥(?:了挥)?(?:手|别)|挥动[左右]?手"#,options:.regularExpression) != nil
        // Exclude objects such as 手机、手袋、手中 or 手里的…
        let hand=#"(?:[左右]?手(?:臂)?|胳膊)"#
        let down=#"(?:放下|垂下|放回|落回|放低)(?:了)?"#+hand+#"(?=$|[，,。；;、\s]|到|至|在|后)"#
        let subject=hand+#"(?:又|再|轻轻|缓缓|慢慢|自然|悄然|逐渐|地|终于|才|也|向下){0,4}(?:落回|落下|垂回|垂下|放下|放回|收回身侧)(?:了)?(?=$|[，,。；;、\s]|身侧|身旁|到|至|在|后)"#
        let lower=text.range(of:down+"|"+subject,options:.regularExpression) != nil
        return (wave,lower)
    }

    private static func requested(_ text:String) -> Bool {
        guard text.rangeOfCharacter(from:CharacterSet(charactersIn:"“”「」『』\"‘’")) == nil else { return false }
        let marked=text.replacingOccurrences(of:#"(挥(?:了挥)?(?:手|别))(?:之后|过后|然后|随后|再|又|后)"#,
                                             with:"$1，",options:.regularExpression)
        let phrases=marked.components(separatedBy:CharacterSet(charactersIn:"，,。；;！!？?\n"))
            .map(actions).filter { $0.wave || $0.lower }
        return phrases.count==2 && phrases[0].wave && !phrases[0].lower && !phrases[1].wave && phrases[1].lower
    }

    static func plan(_ board:DirectorBoard,brief:String,cuts:[Range<Int>],repair:DirectorShotRepair?,
                     in project:Project) throws -> FilmWaveRelease? {
        guard board.cast.count==1,board.shots.count==cuts.count,cuts.count>1,
              board.shots.filter({ $0.moves==["挥手"] }).count==1,
              project.layers.contains(where:{ $0.kind == .group && $0.parentID==nil && $0.order==30 &&
                  $0.name==board.cast[0].name && $0.tags.contains(DirectorFigure.Wave.tag) }),
              requested(brief),let i=board.shots.firstIndex(where:{ $0.moves==["挥手"] }),
              i+1<cuts.count else { return nil }
        let next=i+1,a=board.shots[i],b=board.shots[next]
        let first=actions(a.beat),last=actions(b.beat)
        let gestures=a.beat+b.beat
        guard first.wave,!first.lower,last.lower,!last.wave,b.moves==["静候"],b.gestureTiming==nil,
              !(gestures.contains("左手") && gestures.contains("右手")),
              !FilmActionMatch.reservedShots(brief).contains(where:{ $0==i || $0==next }),
              repair?.gestures[i]?[0]==nil,repair?.gestures[next]?[0]==nil,
              cuts[i].count>=12,cuts[next].count>=12 else { return nil }
        for shot in [a,b] {
            guard shot.actorView==nil,shot.carry==nil,shot.originalPerformance==nil,
                  shot.faceBeat==nil,shot.listenerReaction==nil,shot.duel==nil else { return nil }
        }
        let places=try FilmAgentStory.locations(brief,board:board)
        let staging=try FilmSceneContinuity.plan(board,brief:brief,places:places)
        let holders=try board.propHolders()
        guard places[i]==places[next],staging[i].end==staging[next].start,
              [i,next].allSatisfy({ staging[$0].recalled==nil && staging[$0].start==staging[$0].end &&
                  holders[$0].isEmpty }) else { return nil }
        let cue=a.gestureTiming?.first ?? .init(actor:0,start:0,end:100)
        guard cue.actor==0,let lift=cue.window(cuts[i]) else { return nil }
        let start=cuts[next].lowerBound
        // Aim for three fifths of the new shot, with a half-second
        // minimum when available and room for stillness on long shots.
        let span=min(cuts[next].count-1,max(12,min(22,(cuts[next].count*3+2)/5)))
        return .init(incoming:next,cue:cue,lift:lift,settle:start...(start+span))
    }

    func covers(_ index:Int) -> Bool { index==incoming || index==incoming-1 }

    func frames(_ cut:Range<Int>,index:Int) -> [Int] {
        if index != incoming { return cue.samples(cut) }
        let end=cut.upperBound-1
        return Array(settle)+(settle.upperBound<end ? [end] : [])
    }

    func phase(_ frame:Int) -> Double {
        // End the last outward swing before the elbow opens. Ease to
        // zero speed on the held drawing and start recovery from rest.
        let split=0.69
        func startSlow(_ t:Double) -> Double {
            if t>=0.2 { return t }
            let x=t/0.2
            return t*x*(2-x)
        }
        if frame<settle.lowerBound { return split*(1-startSlow(1-cue.phase(frame,in:lift))) }
        return split+(1-split)*startSlow(cue.phase(frame,in:settle))
    }
}

/// Actors cross picture edits without restarting their walk.
/// Use one monotone path through the staged positions and one footfall clock.
enum FilmWalkMatch {
    struct Run {
        let actor:Int
        let shots:ClosedRange<Int>
        let times:[Int]
        let travel:[Double]
        let tangents:[Double]
        let firstX:Double
        let direction:Double
        let alternateCadence:Bool

        var distance:Double { travel[travel.count-1] }

        func pose(_ frame:Int) -> (x:Double, leg:Double, acting:Double) { pose(Double(frame)) }

        func pose(_ frame:Double) -> (x:Double, leg:Double, acting:Double) {
            let first = times[0], last = times[times.count-1]
            let i = times.indices.dropLast().last(where:{ Double(times[$0]) <= frame }) ?? 0
            let span = Double(times[i+1]-times[i])
            let t = min(1,max(0,(frame-Double(times[i]))/span))
            let u = t*t*(3-2*t)
            let a = travel[i], b = travel[i+1]
            let position = a+(b-a)*u+span*t*(1-t)*((1-t)*tangents[i]-t*tangents[i+1])
            return (firstX+direction*position,min(1,max(0,position/distance)),
                    min(1,max(0,(frame-Double(first))/Double(last-first))))
        }
    }

    private static func seats(_ beat:String) -> Int {
        guard beat.contains("行走接切") else { return 0 }
        var text = beat.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"^\d{1,2}\s*秒\s*[，,]\s*"#,with:"",options:.regularExpression)
        if text.hasPrefix("【"), let end = text.firstIndex(of:"】") {
            text = text[text.index(after:end)...].trimmingCharacters(in:.whitespacesAndNewlines)
        }
        for (label,number) in [("行走接切",1),("双人行走接切",2)] {
            if text == label || text.hasPrefix(label+"，") || text.hasPrefix(label+",") { return number }
        }
        return 0
    }

    static func flagged(_ beat:String) -> Bool { seats(beat) != 0 }

    enum HeadMove:String { case nod = "点头", shake = "摇头" }

    // Keep dialogue, negation and unrelated subjects out of the motion
    // parser. The planner may adjust performance, never swap the speakers.
    private struct HeadClause {
        let name:String
        let move:HeadMove
        let reply:Bool
        let gentle:Bool
        let movement:String
    }
    private static func headClause(_ beat:String) -> HeadClause? {
        guard let comma = beat.lastIndex(where:{ $0 == "，" || $0 == "," }) else { return nil }
        var text = String(beat[beat.index(after:comma)...]).trimmingCharacters(in:.whitespacesAndNewlines)
        let reply = text.hasSuffix("回应")
        if reply || text.hasSuffix("示意") { text.removeLast(2) }
        guard let move = HeadMove(rawValue:String(text.suffix(2))) else { return nil }
        text.removeLast(2)
        let gentle = text.hasSuffix("轻轻")
        if gentle { text.removeLast(2) }
        guard text.range(of:#"^[\p{Han}A-Za-z]{1,8}$"#,options:.regularExpression) != nil,
              !["没","未","不","别","请","叫","让","说","拒绝","没有","不要"].contains(where:text.contains) else { return nil }
        return HeadClause(name:text,move:move,reply:reply,gentle:gentle,movement:String(beat[..<comma]))
    }

    // Only promote a complete named exchange. A lone head movement
    // remains available to ordinary story planning.
    private static func movementBeats(_ original:[String]) -> [String]? {
        var result = original
        var i = 0
        while i < original.count {
            guard let a = headClause(original[i]) else { i += 1; continue }
            guard !a.reply, i+1 < original.count, let b = headClause(original[i+1]),
                  b.reply, a.name != b.name else { return nil }
            let opening = result[0].replacingOccurrences(of:#"^【[^】]*】"#,with:"",options:.regularExpression)
            guard ["和","与","及","跟"].contains(where:{
                opening.hasPrefix(a.name+$0+b.name) || opening.hasPrefix(b.name+$0+a.name)
            }) else { return nil }
            result[i] = a.movement
            result[i+1] = b.movement
            i += 2
        }
        return result
    }

    // Only infer a self-contained walk with explicit continuation and
    // unambiguous direction. Keep the user's text and voice timing intact.
    static func continuityBeats(_ original:[String]) -> [String] {
        guard (2...5).contains(original.count), original[1].contains("继续"), !original.contains(where:flagged),
              let stripped = movementBeats(original), let first = stripped.first, let last = stripped.last else { return original }
        let hold = last.range(of:#"^(?:两人|二人|他们|她们)(?:一起)?(?:停步|停下|停住|站定)$"#,options:.regularExpression) != nil
        let count = original.count-(hold ? 1 : 0)
        guard (2...4).contains(count) else { return original }
        guard first.filter({ "和与及跟".contains($0) }).count == 1,
              !["不","没","别","未","禁止","让","叫","要求","请"].contains(where:first.contains) else { return original }
        let name = #"[\p{Han}A-Za-z]{1,8}"#
        let walk = #"(?:缓缓|慢慢)?(?:向|往|朝)[左右](?:侧身)?(?:行走|走|迈步|前行)$"#
        let start = #"^(?:【[^】]{1,48}】)?"#+name+"[和与及跟]"+name+#"(?:一起|一同|并肩|并排)"#+walk
        let follow = #"^(?:两人|二人|他们|她们)继续(?:一起|一同|并肩|并排)?"#+walk
        guard first.range(of:start,options:.regularExpression) != nil,
              let d = FilmAgentStory.walkingDirection(first) else { return original }
        guard !hold || last == original.last else { return original }
        var beats = original
        for i in 1..<count {
            guard stripped[i].range(of:follow,options:.regularExpression) != nil,
                  FilmAgentStory.walkingDirection(stripped[i]) == d else { return original }
            beats[i] = "双人行走接切，"+original[i]
        }
        return beats
    }

    static func hasRequest(_ visual:String) -> Bool {
        FilmAgentStory.storyBody(visual).map { continuityBeats(FilmAgentStory.storyBeats($0)).contains(where:flagged) } ?? false
    }

    private static let disallowed = ["停","不要","不再","并未","转身","回头","跑","奔","跳","挥手","鞠躬","演示"]

    private static func heading(_ beat:String,actor:String,cast:[DirectorBoard.Role],turn:Bool = false) -> Int? {
        let phrases = beat.components(separatedBy:CharacterSet(charactersIn:"，,、"))
        // The single staged attachment is named “角色 1” by the local
        // director. This literal names it without guessing an unbound role.
        let attached = actor == "角色 1"
        let qualified = phrases.compactMap { original -> Int? in
            let phrase = turn ? DirectorBoard.walkingHeadingClause(original) : original
            guard let name = phrase.range(of:attached ? "附图人物" : actor), let walk = phrase.range(of:#"走|迈步|前行"#,options:.regularExpression),
                  name.upperBound <= walk.lowerBound,
                  !disallowed.contains(where:phrase.contains),
                  (attached ? FilmAgentStory.cast(phrase).isEmpty : cast.filter { phrase.contains($0.name) }.map(\.name)==[actor]) else { return nil }
            return FilmAgentStory.walkingDirection(phrase)
        }
        return qualified.count == 1 ? qualified[0] : nil
    }

    static func requestsPair(_ visual:String) -> Bool {
        guard let body = FilmAgentStory.storyBody(visual) else { return false }
        return continuityBeats(FilmAgentStory.storyBeats(body)).contains { seats($0) == 2 }
    }

    // The normal two-person opening [19,84] leaves no room to walk twice
    // in either direction. Move only the initial marks for an opening pair.
    static func openingMarks(_ original:[String],cast:[DirectorBoard.Role]) -> [Int]? {
        let beats = continuityBeats(original)
        guard cast.count == 2, beats.count >= 2, seats(beats[1]) == 2,
              let a = pairHeading(beats[0],cast:cast),
              let b = pairHeading(beats[1],cast:cast), a.direction == b.direction else { return nil }
        return a.direction > 0 ? [24,54] : [46,76]
    }

    private static func pairHeading(_ beat:String,cast:[DirectorBoard.Role]) -> (actors:[Int],direction:Int)? {
        let visual = beat.replacingOccurrences(of:#"“[^”]*”|「[^」]*」|『[^』]*』|"[^"]*""#,with:" ",options:.regularExpression)
        let phrases = visual.components(separatedBy:CharacterSet(charactersIn:"，,、"))
        let answers = phrases.compactMap { phrase -> (actors:[Int],direction:Int)? in
            guard phrase.range(of:#"走|迈步|前行"#,options:.regularExpression) != nil,
                  !disallowed.contains(where:phrase.contains), let d = FilmAgentStory.walkingDirection(phrase) else { return nil }
            // Match literal storyboard names before consulting old material
            // aliases. Require both names in subject position, not a target
            // of 看向 or an actor named inside a line of dialogue.
            if cast.count == 2 {
                let names = cast.map { NSRegularExpression.escapedPattern(for:$0.name) }
                let pair = "(?:"+names[0]+"[和与及跟]"+names[1]+"|"+names[1]+"[和与及跟]"+names[0]+")"
                let prefix = #"^(?:【[^】]*】)?(?:固定机位|全景|双人镜头|镜头横移)?"#
                let group = seats(beat) == 2 ? "(?:"+pair+"|两人|二人|他们|她们)" : pair
                let move = #"(?:(?:继续|一起|一同|并排|并肩|缓缓|慢慢|快步|侧身|朝左|朝右|往左|往右|向左|向右|从左向右|从右向左|从左往右|从右往左|从左到右|从右到左))*?(?:行走|走|迈步|前行)"#
                let compact = String(phrase.filter { !$0.isWhitespace })
                if compact.range(of:prefix+group+move,options:.regularExpression) != nil { return ([0,1],d) }
            }
            let pair = FilmAgentStory.coordinatedSubjects(phrase)
            guard pair.count == 2, Set(FilmAgentStory.cast(phrase)) == Set(pair) else { return nil }
            let ids = pair.compactMap { name in cast.firstIndex(where:{ $0.name == name }) }.sorted()
            return ids.count == 2 ? (ids,d) : nil
        }
        return answers.count == 1 ? answers[0] : nil
    }

    struct Exchange {
        struct Cue {
            let actor:Int
            let move:HeadMove
            let start:Int
            let end:Int
            let strength:Int
            func offset(_ frame:Int) -> (rotation:Double,x:Double) {
                guard frame > start,frame < end else { return (0,0) }
                let phase = Double.pi*Double(frame-start)/Double(end-start)
                let envelope = sin(phase)*sin(phase)*Double(strength)/100
                let side = actor == 0 ? 1.0 : -1.0
                switch move {
                case .nod: return (side*13*envelope,0)
                case .shake:
                    let sway = sin(2*phase)*envelope
                    return (side*16*sway,13*sway)
                }
            }
        }
        let incoming:Int
        let signal:Cue
        let reply:Cue
        func frames(in cut:Range<Int>,voice:Int? = nil) -> [Int] {
            var result = Set<Int>()
            if let voice, cut.contains(voice) { result.insert(voice) }
            for cue in [reply,signal] {
                // A shake crosses neutral at its midpoint. Inspect an
                // excursion on the visible side of the cut instead.
                let visible = cut.filter { $0 > cue.start && $0 < cue.end }
                if let peak = visible.max(by:{ abs(cue.offset($0).rotation) < abs(cue.offset($1).rotation) }) {
                    result.insert(peak)
                }
            }
            for f in [cut.lowerBound,cut.upperBound-1,cut.lowerBound+cut.count/2] where result.count < 3 { result.insert(f) }
            return result.sorted()
        }
    }

    // A single clock straddles the cut. The first actor returns to
    // neutral while the partner begins to answer on the incoming shot.
    static func exchanges(_ board:DirectorBoard,brief:String,seconds:Int) throws -> [Exchange] {
        guard board.issuedWalking != true,requestsPair(brief) || board.shots.contains(where:{ $0.walkExchange != nil }) else { return [] }
        try board.validateClock(seconds)
        let beats = FilmAgentStory.storyBody(brief).map { continuityBeats(FilmAgentStory.storyBeats($0)) } ?? []
        let cuts = board.cuts(seconds)
        var result = [Exchange]()
        for (i,shot) in board.shots.enumerated() {
            let timing = shot.walkExchange
            let bad = DirectionFailure("镜 \(i+1) 的 walkExchange 需要两位同行者在相邻镜各自点头或摇头回应，每镜至少一秒，延迟 2–8 帧，强度 40–100。")
            guard i > 0,beats.indices.contains(i),seats(beats[i]) == 2,
                  let b = headClause(beats[i]), b.reply else {
                if timing != nil { throw bad }
                continue
            }
            guard let a = headClause(beats[i-1]), !a.reply, board.cast.count == 2,
                  let actor = board.cast.firstIndex(where:{ $0.name == a.name }),
                  board.cast[1-actor].name == b.name, timing?.valid != false,
                  cuts[i-1].count >= 24, cuts[i].count >= 24 else { throw bad }
            let seam = cuts[i].lowerBound
            let radius = min(12,cuts[i-1].count/3,cuts[i].count/3)
            let onset = seam+(timing?.delay ?? 4)
            let length = min(24,cuts[i].upperBound-1-onset)
            let signal = Exchange.Cue(actor:actor,move:a.move,start:seam-radius,end:seam+radius,
                                      strength:timing?.strength ?? (a.gentle ? 55 : 90))
            let reply = Exchange.Cue(actor:1-actor,move:b.move,start:onset,end:onset+length,
                                     strength:timing?.replyStrength ?? (b.gentle ? 55 : 85))
            result.append(.init(incoming:i,signal:signal,reply:reply))
        }
        return result
    }

    // Separation is cubic between cut marks. Endpoint checks alone can
    // miss an interior squeeze even with monotone individual trajectories.
    static func minimumGap(_ left:Run,_ right:Run) -> Double? {
        guard left.times == right.times, left.times.count >= 2,
              [left.travel,left.tangents,right.travel,right.tangents].allSatisfy({ $0.count == left.times.count }) else { return nil }
        var minimum = Double.infinity
        for i in 0..<(left.times.count-1) {
            let dt = Double(left.times[i+1]-left.times[i])
            guard dt > 0 else { return nil }
            func gap(_ j:Int) -> Double {
                (right.firstX+right.direction*right.travel[j])-(left.firstX+left.direction*left.travel[j])
            }
            func slope(_ j:Int) -> Double {
                dt*(right.direction*right.tangents[j]-left.direction*left.tangents[j])
            }
            let start = gap(i), end = gap(i+1), c = slope(i), last = slope(i+1)
            let a = 2*(start-end)+c+last
            let b = 3*(end-start)-2*c-last
            guard [a,b,c,start,end].allSatisfy(\.isFinite) else { return nil }
            minimum = min(minimum,start,end)
            var roots = [Double]()
            if abs(a) < 1e-10 {
                if abs(b) > 1e-10 { roots.append(-c/(2*b)) }
            } else {
                let disc = b*b-3*a*c
                if disc >= 0 { roots = [(-b-sqrt(disc))/(3*a),(-b+sqrt(disc))/(3*a)] }
            }
            for u in roots where u > 0 && u < 1 {
                minimum = min(minimum,((a*u+b)*u+c)*u+start)
            }
        }
        return minimum
    }

    static func runs(_ board:DirectorBoard,brief:String,seconds:Int,staging:[FilmSceneContinuity.Staging],
                     places:[String]) throws -> [Run] {
        guard hasRequest(brief), let body = FilmAgentStory.storyBody(brief) else { return [] }
        let cuts = board.cuts(seconds), beats = continuityBeats(FilmAgentStory.storyBeats(body))
        guard beats.count <= cuts.count, staging.count == cuts.count, places.count == cuts.count else {
            throw DirectionFailure("行走接切需要原文和分镜逐镜对应。")
        }
        var groups = [(range:ClosedRange<Int>,actors:[Int],heading:Int)]()
        for (i,beat) in beats.enumerated() where flagged(beat) {
            try Task.checkCancellation()
            let count = seats(beat)
            let labels = Set(beat.components(separatedBy:CharacterSet(charactersIn:"，,、"))
                .map(seats).filter { $0 > 0 })
            guard labels.count == 1 else {
                throw DirectionFailure("同一镜不能同时指定单人和双人行走接切。请只保留一种。")
            }
            let guide = count == 2
                ? "请在两镜写明同一组两位演员，例如「小狐狸和小兔一起向右侧身走」。"
                : "请在两镜写明同一位侧身演员和行走方向。"
            let example = DirectionFailure("镜 \(i+1) 的行走接切需要同场的同向步行。只有单人末镜能接续指定的走动转身。"+guide)
            let turn = DirectorBoard.requestsWalkingTurn(beat)
            if turn || board.shots[i].turnIntoView == true {
                guard turn,count == 1,board.cast.count == 1,board.shots[i].turnIntoView == true,
                      board.shots[i].actorView?.actor == 0 else { throw example }
            }
            guard i > 0, places[i-1] == places[i], staging[i].recalled == nil else { throw example }
            func advancing(_ actor:Int,_ d:Int) -> Bool {
                let left = staging[i-1], right = staging[i]
                return board.shots[i-1].moves[actor] == "前行" && board.shots[i].moves[actor] == "前行" &&
                    (left.end[actor]-left.start[actor])*d >= 4 && (right.end[actor]-right.start[actor])*d >= 4 &&
                    left.end[actor] == right.start[actor]
            }
            let selected:[Int], d:Int
            if count == 2 {
                guard let first = pairHeading(beats[i-1],cast:board.cast), let second = pairHeading(beat,cast:board.cast),
                      first.actors == second.actors, first.direction == second.direction,
                      second.actors.allSatisfy({ advancing($0,second.direction) }) else { throw example }
                (selected,d) = second
            } else {
                let choices = board.cast.indices.compactMap { actor -> (Int,Int)? in
                    let name = board.cast[actor].name
                    guard let a = heading(beats[i-1],actor:name,cast:board.cast), let b = heading(beat,actor:name,cast:board.cast,turn:turn),
                          a == b, advancing(actor,a) else { return nil }
                    return (actor,a)
                }
                guard choices.count == 1, let pick = choices.first else { throw example }
                selected = [pick.0]; d = pick.1
            }
            if let previous = groups.last, previous.range.upperBound == i-1 {
                guard previous.actors == selected, previous.heading == d, i-previous.range.lowerBound < 4 else {
                    throw DirectionFailure("一次行走接切最多串联 4 个镜头，不能中途换人或改方向。")
                }
                groups[groups.count-1].range = previous.range.lowerBound...i
            } else {
                groups.append((i-1...i,selected,d))
            }
        }
        for group in groups {
            guard group.range.dropLast().allSatisfy({ board.shots[$0].actorView == nil }) else {
                throw DirectionFailure("行走接切中的转身只能放在最后一镜，之前请保留同一侧身视角。")
            }
        }
        return try groups.flatMap { group -> [Run] in
            let r = group.range
            let frames = r.map { cuts[$0].lowerBound } + [cuts[r.upperBound].upperBound-1]
            let width = zip(frames,frames.dropFirst()).map { Double($1-$0) }
            let alternate = group.actors.dropFirst().first
            let runs = group.actors.map { actor in
                let first = staging[r.lowerBound].start[actor]
                let distance = [0.0] + r.map { Double(abs(staging[$0].end[actor]-first))*19.2 }
                let secants = distance.indices.dropLast().map { (distance[$0+1]-distance[$0])/width[$0] }
                var derivative = [0.0]
                for j in 1..<(frames.count-1) {
                    // Weighted harmonic tangent through each exact cut position.
                    let w0 = 2*width[j]+width[j-1], w1 = width[j]+2*width[j-1]
                    derivative.append((w0+w1)/(w0/secants[j-1]+w1/secants[j]))
                }
                derivative.append(0)
                return Run(actor:actor,shots:r,times:frames,travel:distance,tangents:derivative,firstX:Double(first)*19.2,
                           direction:Double(group.heading),alternateCadence:alternate == actor)
            }
            if runs.count == 2 {
                guard let gap = minimumGap(runs[0],runs[1]), gap >= 18*19.2-1e-8 else {
                    throw DirectionFailure("双人行走接切途中两位演员过于接近，间距不足舞台宽度的 18%，请拉开站位或统一两人的位移。")
                }
            }
            return runs
        }
    }
}
