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
        guard hasRequest(brief), let body = FilmAgentStory.storyBody(brief) else { return [] }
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
