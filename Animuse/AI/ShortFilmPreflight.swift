import Foundation

/// Editorial heuristics only: no camera/pose measurement, LLM, file or network work.
enum ShortFilmPreflight {
    enum Concern: String {
        case croppedTravel, onCameraTravel, directionChange, repeatedCoverage, denseNarration
        var advice: String {
            switch self {
            case .croppedTravel: return "走跑镜头用特写，可能看不到落脚。若要交代全身动作，试试远景。"
            case .onCameraTravel: return "正面走跑会原地踏步。想要横穿画面，改用侧面或自动。"
            case .directionChange: return "相邻走跑镜头的站位对调，可能改变移动方向。若不是有意掉头，请核对剪点。"
            case .repeatedCoverage: return "连续三镜的景别和运镜相同。可以改变一次构图，让这个切点更明确。"
            case .denseNarration: return "旁白可能放不进这个镜头。可先缩短句子，或给它多留几帧。"
            }
        }
    }

    struct Note: Identifiable, Equatable {
        var shot: Int    // zero based
        var concern: Concern
        var id: String { "\(shot):\(concern.rawValue)" }
    }

    static func check(_ draft: ShortFilmDraft, narrating: Bool) -> [Note] {
        let shots = draft.shots
        var notes = [Note]()
        func add(_ shot: Int, _ concern: Concern) { notes.append(Note(shot: shot, concern: concern)) }
        func travels(_ shot: ShortFilmShot) -> Bool { ["walk", "run"].contains(shot.motion) }
        for (i, shot) in shots.enumerated() {
            if travels(shot) {
                if shot.framing == "detail" { add(i, .croppedTravel) }
                if shot.characterView == "front" { add(i, .onCameraTravel) }
                if i > 0 {
                    let previous = shots[i - 1]
                    if travels(previous), previous.look == shot.look, draft.continuity != "independent",
                       let from = previous.blocking, let to = shot.blocking,
                       (from == "left" && to == "right") || (from == "right" && to == "left") {
                        add(i, .directionChange)
                    }
                }
            }

            if i >= 2, draft.continuity != "independent", shot.framing != nil, shot.framing != "auto",
               shots[(i-2)..<i].allSatisfy({ $0.look == shot.look && $0.framing == shot.framing && $0.camera == shot.camera }),
               i == 2 || !(shots[i-3].look == shot.look && shots[i-3].framing == shot.framing && shots[i-3].camera == shot.camera) {
                add(i, .repeatedCoverage)
            }
            if narrating, shot.duration.isFinite, shot.duration > 0, speakingEstimate(shot.narration) > shot.duration {
                add(i, .denseNarration)
            }
        }
        return notes
    }

    /// Rough time budget, not a text-to-speech guarantee. Scripts with no spaces
    /// contribute roughly 3.5 letters/sec; Latin-like words roughly 2.5/sec.
    private static func speakingEstimate(_ line: String) -> Double {
        var wide = 0, words = 0
        var inWord = false
        for scalar in line.unicodeScalars.prefix(ShortFilmDirector.narrationLimit * 12) {
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x9FFF, 0xAC00...0xD7AF, 0x20000...0x3134F:
                wide += 1
                inWord = false
            default:
                if CharacterSet.alphanumerics.contains(scalar) {
                    if !inWord { words += 1 }
                    inWord = true
                } else {
                    inWord = false
                }
            }
        }
        return Double(wide) / 3.5 + Double(words) / 2.5
    }
}
