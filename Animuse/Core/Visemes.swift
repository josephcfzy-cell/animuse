import Foundation

/// Phoneme-level lip sync from pinyin: Apple Speech transcribes the audio with word timestamps,
/// the text is transliterated to tone-less pinyin, and each syllable maps to one of four mouth shapes
/// (0 closed · 1 small · 2 open · 3 wide) spread across the word's duration.
public enum Visemes {
    public struct Word: Hashable {
        public var text: String      // pinyin syllables separated by spaces (zh) or plain English (en)
        public var start: Double
        public var duration: Double
        public var language: String  // "zh" | "en"
        public init(text: String, start: Double, duration: Double, language: String = "zh") {
            self.text = text; self.start = start; self.duration = duration; self.language = language
        }
    }

    static let wide = ["a", "ai", "ao", "an", "ang", "ia", "iao", "ian", "iang", "ua", "uai", "uan", "uang"]
    static let small = ["i", "in", "ing", "ie", "ü", "ün", "üe", "u", "un", "ui", "iu", "er"]
    static let closedInitials: Set<String> = ["b", "p", "m"]

    /// Mouth index for one pinyin syllable (tone marks removed).
    public static func index(forPinyin syl: String) -> Int {
        let s = syl.lowercased().trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return 0 }
        if s == "mm" || s == "m" { return 0 }
        // longest final match wins
        for f in wide where s.hasSuffix(f) || s.contains(f) { return 3 }
        for f in small where s.hasSuffix(f) { return 1 }
        if s.contains("o") || s.contains("e") { return 2 }
        if s.contains("i") || s.contains("u") || s.contains("v") { return 1 }
        return 2
    }

    static func initial(_ syl: String) -> String? {
        let initials = ["zh", "ch", "sh", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "j", "q", "x", "r", "z", "c", "s", "y", "w"]
        return initials.first { syl.hasPrefix($0) }
    }

    // MARK: English (grapheme → viseme)

    static let englishWide = ["aa", "ah", "aw", "ow", "ay", "ai", "ar", "oa", "a"]
    static let englishSmall = ["ee", "ea", "ie", "ei", "ey", "i", "y"]
    static let englishRounded = ["oo", "ou", "uw", "u", "w"]
    static let englishOpen = ["th", "er", "ir", "ur", "or", "e", "o"]

    /// Longest-match grapheme rules; silent final 'e' is ignored.
    public static func index(forEnglishWord word: String) -> [Int] {
        var w = word.lowercased().filter { $0.isLetter }
        if w.count > 2, w.hasSuffix("e"), !w.hasSuffix("le") { w.removeLast() }
        guard !w.isEmpty else { return [2] }
        var out: [Int] = []
        var i = w.startIndex
        while i < w.endIndex {
            let rest = String(w[i...])
            if i == w.startIndex, let f = rest.first, "bpm".contains(f) { out.append(0); i = w.index(after: i); continue }
            if i == w.startIndex, rest.hasPrefix("sh") || rest.hasPrefix("ch") { out.append(1); i = w.index(i, offsetBy: 2); continue }
            if i == w.startIndex, rest.hasPrefix("th") { out.append(2); i = w.index(i, offsetBy: 2); continue }
            if i == w.startIndex, rest.hasPrefix("f") || rest.hasPrefix("v") { out.append(2); i = w.index(after: i); continue }
            if let g = englishWide.first(where: { rest.hasPrefix($0) }) { out.append(3); i = w.index(i, offsetBy: g.count); continue }
            if let g = englishSmall.first(where: { rest.hasPrefix($0) }) { out.append(1); i = w.index(i, offsetBy: g.count); continue }
            if let g = englishRounded.first(where: { rest.hasPrefix($0) }) { out.append(1); i = w.index(i, offsetBy: g.count); continue }
            if let g = englishOpen.first(where: { rest.hasPrefix($0) }) { out.append(2); i = w.index(i, offsetBy: g.count); continue }
            i = w.index(after: i)   // consonant: no mouth change
        }
        if out.isEmpty { out = [2] }
        return out
    }

    // MARK: Japanese (kana → romaji), Korean (Hangul → romanised jamo), Spanish (Latin rules)

    /// Katakana/hiragana → romaji via the system transform; kanji stay as-is (Speech output for ja is kana-heavy).
    public static func toRomaji(_ text: String) -> String {
        var s = text.applyingTransform(.latinToKatakana, reverse: true) ?? text
        s = s.applyingTransform(.stripCombiningMarks, reverse: false) ?? s
        return s.lowercased()
    }

    /// Hangul syllable → (onset, vowel, coda) romanised. 알 → ("", "a", "l"), 한 → ("h", "a", "n").
    public static func decomposeHangul(_ ch: Character) -> (String, String, String)? {
        guard let scalar = ch.unicodeScalars.first, scalar.value >= 0xAC00, scalar.value <= 0xD7A3 else { return nil }
        let i = Int(scalar.value - 0xAC00)
        let onsets = ["g", "kk", "n", "d", "tt", "r", "m", "b", "pp", "s", "ss", "", "j", "jj", "ch", "k", "t", "p", "h"]
        let vowels = ["a", "ae", "ya", "yae", "eo", "e", "yeo", "ye", "o", "wa", "wae", "oe", "yo", "u", "weo", "we", "wi", "yu", "eu", "ui", "i"]
        let codas = ["", "k", "k", "k", "n", "n", "n", "t", "l", "k", "m", "l", "l", "l", "p", "l", "m", "p", "p", "t", "t", "ng", "t", "t", "k", "t", "p", "t"]
        return (onsets[i / 588], vowels[(i % 588) / 28], codas[i % 28])
    }

    public static func romanizeHangul(_ text: String) -> String {
        var out = ""
        for ch in text {
            if let (o, v, c) = decomposeHangul(ch) { out += o + v + c + " " }
            else { out.append(ch) }
        }
        return out
    }

    /// Visemes for a non-Chinese, non-English language word ("ja" | "ko" | "es").
    public static func sequence(forWord text: String, language: String) -> [Int] {
        switch language {
        case "ja":
            let romaji = toRomaji(text)
            var out: [Int] = []
            for syllable in romaji.split(whereSeparator: { $0.isWhitespace || $0 == "。" || $0 == "、" }) {
                let s = String(syllable)
                if s == "n" { out.append(0); continue }
                out += index(forEnglishWord: s)
            }
            return out.isEmpty ? [2] : out
        case "ko":
            let roman = romanizeHangul(text)
            var out: [Int] = []
            for syllable in roman.split(separator: " ") {
                let s = String(syllable)
                if s.hasSuffix("n") || s.hasSuffix("m") || s.hasSuffix("ng") { out += index(forEnglishWord: String(s.dropLast(s.hasSuffix("ng") ? 2 : 1))); out.append(0) }
                else { out += index(forEnglishWord: s) }
            }
            return out.isEmpty ? [2] : out
        case "es":
            return index(forEnglishWord: text.replacingOccurrences(of: "ll", with: "y").replacingOccurrences(of: "qu", with: "k"))
        default:
            return sequence(forWord: text)
        }
    }

    public static func isCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0.value >= 0x2E80 && $0.value <= 0x9FFF }
    }

    /// Viseme sequence for a pinyin word (closed onset for b/p/m). English goes through `index(forEnglishWord:)`.
    public static func sequence(forWord text: String) -> [Int] {
        let syllables = text.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !syllables.isEmpty else { return [index(forPinyin: text)] }
        var out: [Int] = []
        for syl in syllables {
            if let ini = initial(syl), closedInitials.contains(ini) { out.append(0) }
            out.append(index(forPinyin: syl))
        }
        return out
    }

    /// Discrete switch keys for the mouth layer (child index = shape index, same order as the factory).
    public static func keys(words: [Word], fps: Int, childCount: Int, endTime: Double) -> [Keyframe] {
        keys(words: words, clock: FrameClock(nominal: fps), childCount: childCount, endTime: endTime)
    }

    /// Quantize recognized word spans as a unit. Do not let a long phoneme
    /// sequence spill into a later word or past the end of the shot.
    public static func keys(words: [Word], clock: FrameClock, childCount: Int, endTime: Double) -> [Keyframe] {
        guard (1...240).contains(clock.rate), childCount > 0,
              let end = clock.count(seconds: endTime), end <= 1_000_000 else { return [] }
        let spoken = words.filter {
            $0.start.isFinite && $0.start >= 0 && $0.start < endTime &&
            $0.duration.isFinite && $0.duration > 0 && !$0.text.isEmpty && $0.text.utf8.count <= 16_384
        }.sorted { $0.start < $1.start }
        guard !spoken.isEmpty else { return [] }
        func frame(_ time: Double) -> Int {
            min(end, Int((min(endTime, time) * clock.rate).rounded()))
        }
        var keys = [Keyframe]()
        func put(_ n: Int, _ slot: Int) {
            let t = min(endTime, clock.seconds(n))
            let value = Double(max(0, min(childCount - 1, slot)))
            if keys.last?.time == t { keys[keys.count - 1].value = value; return }
            keys.append(Keyframe(time: t, value: value, easing: .linear))
        }
        put(0, 0)
        for (i, w) in spoken.enumerated() {
            let a = min(end - 1, frame(w.start))
            let next = i + 1 < spoken.count ? min(end - 1, frame(spoken[i + 1].start)) : end
            let b = min(next, max(a + 1, frame(w.start + w.duration)))
            guard b > a else { continue }
            let seq: [Int]
            switch w.language {
            case "en": seq = index(forEnglishWord: w.text)
            case "zh": seq = sequence(forWord: w.text)
            default: seq = sequence(forWord: w.text, language: w.language)
            }
            guard !seq.isEmpty else { continue }
            let span = b - a, steps = min(span, seq.count)
            for j in 0..<steps {
                let from = j * seq.count / steps, to = (j + 1) * seq.count / steps
                // On a very short syllable, keep its vowel rather than just a closure.
                let level = seq[from..<to].max() ?? 0
                put(a + (j * span / steps), level)
            }
            put(b, 0)
        }
        put(end, 0)
        return keys
    }
}
