#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-film-motion.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
struct ShortFilmShot { var duration: Double }
struct ShortFilmDraft { var format: String?; var duration: Double; var shots: [ShortFilmShot] }
enum ShortFilmDirector {
    static let minimumShotSeconds = 1.5
    static func frameRate(for format: String?) -> Int { format == "cinema" ? 24 : 30 }
    static func normalize(_ story: ShortFilmDraft, requestedSeconds: Double) throws -> ShortFilmDraft { story }
}
SWIFT
awk '/^private enum FilmSample:|^private struct FilmMotionWindow:/ { on = 1 } /^private struct FilmMovingMonitor:/ { on = 0 } /^private actor ShortFilmFrameBuilder/ { exit } on { print }' \
    Animuse/UI/ShortFilmSheet.swift >> "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'

func checkWindows() {
    var specimens = 0
    for format in ["cinema", "portrait"] {
        let rate = ShortFilmDirector.frameRate(for: format)
        for n in Int(1.5 * Double(rate))...(rate * 7) {
            let lengths = [rate * 4, n, rate * 5, rate * 3 + 1]
            let story = ShortFilmDraft(format: format,
                                       duration: Double(lengths.reduce(0,+))/Double(rate),
                                       shots: lengths.map { .init(duration: Double($0)/Double(rate)) })
            for i in lengths.indices {
                let cut = FilmTrim(story, index: i)
                for sample in FilmSample.allCases {
                    let window = FilmMotionWindow(cut: cut, sample: sample)
                    precondition(window.playbackRate == Double(rate)/2)
                    precondition(window.frames.count <= 45 && !window.frames.isEmpty)
                    precondition(window.frames.allSatisfy { (cut.start ..< cut.start + cut.count).contains($0) })
                    precondition(zip(window.frames, window.frames.dropFirst()).allSatisfy { $1 - $0 == 2 })
                    precondition(abs(window.frames.min(by: { abs($0-cut.frame(at: sample)) < abs($1-cut.frame(at: sample)) })! - cut.frame(at: sample)) <= 1)
                    if sample == .first { precondition(window.frames.first == cut.start) }
                    if sample == .last { precondition(window.frames.last! >= cut.start + cut.count - 2) }
                    specimens += 1
                }
            }
        }
    }
    print("PASS \(specimens) real preview windows: 24/30fps, no adjacent-shot bleed, 3s cap, correct half-cadence")
}
checkWindows()
SWIFT
"${SWIFTC:-swiftc}" -module-cache-path "$work/modules" "$work/main.swift" -o "$work/tests"
"$work/tests"
