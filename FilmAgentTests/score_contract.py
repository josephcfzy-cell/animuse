"""Static wiring + independent cue-clock arithmetic; does NOT run Swift, a model or a renderer."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
controller = (root / "Animuse/App/AppModel+FilmAgent.swift").read_text()
board = (root / "Animuse/App/ProductionAgent.swift").read_text()
editor = (root / "Animuse/UI/DirectorSheet.swift").read_text()
wire_fixture = (root / "FilmAgentTests/BoardChecks.swift").read_text()


def in_order(text, *parts):
    pos = 0
    for part in parts:
        pos = text.index(part, pos) + len(part)


in_order(controller, "var instruction = DirectorBoard.instructions", "try board.checked(brief:brief)",
         "client.reviewedBoard(system:instruction", "let board = voicePlan.paced(script.board)",
         "let muted = FilmAgentStory.muted(brief)", "if muted {",
         "let wantMusic = film.audio == nil && FilmAgentStory.music(brief)",
         "wantMusic ? try board.musicPlan(seconds) : nil", "AudioMixFiles.render(mix",
         "AudioMixEngine.publish(", "filmAgent.steps.append(contentsOf:musicPlan.notes)", "createDocument(film")
in_order(board, "case felt, strings, pulse, bed", "let cue, cue != .bed, (0...75).contains(cueAt)",
         "(frames.count * min(75,max(0,cueAt ?? 0)) + 50) / 100", "try s.checkedCue(number:i+1)",
         "Optional per-shot music", "func musicPlan(", "try validateClock(seconds)",
         "try shot.checkedCue(number:i+1)", "case .some(.bed):", "continue",
         "range.lowerBound + shot.cueOffset(in:range)", "frames:(range.upperBound-start)*2000",
         "cue.makeClip(start:Double(start)/24", "try mix.validate()")
in_order(editor, "musicEnabled:music", "Toggle(\"按分镜配乐",
         "client.reviewedBoard(system:instruction,input:input,brief:visualBrief)",
         "if music {", "let mix = try b.music(seconds)", "struct DirectorShotEditor",
         "revised.cueAt = nil", "if musicEnabled {", "value:cueEntry,in:0...75")
in_order(wire_fixture, "CloudProvider.anthropic,.openAI", "FilmFixture.reset(boards:[bad,board])",
         "vm.commits == 1", "mix.isPublished(in:again)", "AudioMixEngine.render(isolate", "provider cannot enable music")

# Compare a rational ideal offset with integer implementation for every supported
# duration, including over-approximations of reachable shot lengths.
checked = ties = 0
for length in range(12, 1441):
    for percent in range(76):
        ideal = length * percent
        offset = (ideal + 50) // 100
        assert -50 <= ideal - offset * 100 < 50
        assert 0 <= offset <= length - 3
        if ideal % 100 == 50:
            assert offset == ideal // 100 + 1
            ties += 1
        # Decoder sample boundaries after seconds conversion, placing the cue
        # as late in a 60-second project as its enclosing shot permits.
        start = 1440 - length + offset
        frames = (length - offset) * 2000
        assert round(start / 24 * 48000) + round(frames / 48000 * 48000) == 60 * 48000
        checked += 1

# Verify the fixed URLProtocol witness against the board clock separately.
weights = [4, 3, 3, 2, 3, 5]
cuts = [12 * i + sum(weights[:i]) * (144 - 72) // sum(weights) for i in range(7)]
assert cuts == [0, 26, 49, 72, 91, 114, 144]
starts = [0, 38, 66, 72, 91, 114]  # bed, shot 2 (50%), shot 3 (75%), then 4/5/6
ends = [144] + cuts[2:]
assert [s * 2000 for s in starts] == [0, 76000, 132000, 144000, 182000, 228000]
assert [(b - a) * 2000 for a, b in zip(starts, ends)] == [288000, 22000, 12000, 38000, 46000, 60000]
print(f"PASS source only: DirectorBoard → native music route, {checked} duration/onset combinations, {ties} tie cases")
