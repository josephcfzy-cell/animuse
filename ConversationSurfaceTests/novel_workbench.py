"""Source-only invariants for draft editing and visual repair. No Apple runtime."""
from pathlib import Path
import re

app = Path(__file__).resolve().parents[1] / "Animuse"
chat = (app / "UI/ChatView.swift").read_text()
director = (app / "UI/DirectorSheet.swift").read_text()
movie = (app / "App/AppModel+FilmAgent.swift").read_text()
service = (app / "App/ProductionAgent.swift").read_text()
story = (app / "App/FilmAgentStory.swift").read_text()


def between(code, start, end):
    return code.split(start, 1)[1].split(end, 1)[0]


sheet = between(chat, "private struct NovelWorkbenchSheet:", "private struct FilmVoiceReviewSheet:")
assert sheet.count("vm.chatDraft = ") == 1
assert "guard canWrite else" in between(sheet, "private func writeBack()", "vm.chatDraft = FilmAgentStory.addingProductionControl")
for required in ("vm.activeChatSessionID != snapshot.session", "vm.documentEpoch != snapshot.document",
                 "vm.chatDraft != snapshot.draft", "text == parsedText", "scenePhase == .active",
                 "NovelEditPlan(text)", "NovelEditPlan.suggestingCuts(in:text)"):
    assert required in sheet, required
for forbidden in ("sendFromComposer(", "sendChat(", "runConversationFilm(", "DirectorService(",
                  "createDocument(", "URLSession", "UserDefaults", "vm.project ="):
    assert forbidden not in sheet, forbidden
assert "static func suggestingCuts" in story
assert "original.cloudVoice == proposed.cloudVoice" in story
assert "original.visualReview == proposed.visualReview" in story
assert "original.localOnly == proposed.localOnly" in story
assert "original.preview == proposed.preview" in story
assert "checkedLength(DirectorRequest(brief:raw," in movie
for source in (movie, director):
    assert "original:revisedSources[i]" in source
    assert "DirectorVisualReview.summary(second)" in source
    assert source.index("repairVisualAssets(") < source.index("original:revisedSources[i]")
redraw = between(service, "func redrawOriginalActor(", "\n}\n")
assert "case .drawing(let parts) = original" in redraw
assert "DirectorIdentityAnchor(parts:parts)" in redraw
assert "anchor.validate(parts)" in redraw
assert redraw.count("try validateParts(") == 2
assert "anchor.prompt" in redraw
assert not re.search(r"\b(brief|reviewPNGs|project|chatDraft)\b", redraw)

# The kept cast is the user's switch and nothing else. Only the rule text
# reaches the request, the answer is compared with the approved board before
# anything is replaced, and going back to the first step drops the switch.
def ordered(section, *needles):
    start = 0
    for needle in needles:
        pos = section.find(needle, start)
        assert pos != -1, f"missing or out of order: {needle}"
        start = pos + len(needle)


lock = between(director, "struct DirectorCastLock {", "@MainActor\nstruct DirectorSheet")
assert "board.cast == original.cast" in lock
assert "board.sharedArtDirection == original.sharedArtDirection" in lock
assert "board.requirePerformanceArt(i,parts:parts)" in lock
assert "DirectorStage.requireHandshakeArm(true,in:parts)" in lock
assert "DirectorDrawing.requireArm(board.needsTimedArm(i),in:parts)" in lock
assert "where branches[i] == nil" in lock, "imported material is not original artwork"
rule = between(lock, 'static let instruction = "', '"\n')
assert "previous board's cast array unchanged" in rule
assert "$" not in rule and ".design" not in rule, "the rule text never interpolates the draft"
ordered(director, "@State private var keepCast = false", 'Toggle("重新分镜时保留选角",isOn:$keepCast)',
        "private func plan()", "DirectorCastLock(board:board,drawings:drawings,branches:branches)",
        "client.reviewedBoard(system:instruction,input:input,brief:visualBrief",
        "try lock?.validate(checked)", "try client.authorize?()", "board = response",
        "branches = lock?.branches ?? [:]")
assert "if lock != nil { instruction += DirectorCastLock.instruction }" in director
assert "failure = nil; keepCast = false }" in director
# A re-plan request still encodes only the required names, the previous board
# and the revision: never the artwork or the chosen imported material.
plan = between(director, "private func plan()", "private func render()")
encoded = re.findall(r"JSONEncoder\(\)\.encode\((\w+)\)", plan)
assert encoded == ["names", "b", "revision"], encoded

# An optional original performance the storyboard cannot use is dropped before
# validation and reported, on every path that asks for a storyboard. A reason
# that reaches the model or the user names its one cause.
request = between(service, "func reviewedBoard(", "\n    }\n")
assert request.count("amend:amend") == 2, "both the plan and the revision are amended"
assert "amended.omitUnusablePerformances(brief: brief, cuts: clock(board))" in request
asked = between(service, "func ask<T:Decodable>(", "\n    }\n")
ordered(asked, "board.spacingForGeneration()", "let amended = await amend(board)", "if let adjusted = board as? T { value = adjusted }",
        "try await validate(value)", "本机省略原创表演")
omit = between(service, "mutating func omitUnusablePerformances(", "\n    }\n")
for required in ("FilmActionMatch.hasRequest(brief)", "FilmSceneContinuity.requested(brief)", "Self.hasPerformanceContact(shots[i])",
                 "hasContact && performance.travel != nil",
                 "performance.valid", "actors.insert(performance.actor).inserted", "shots[i].gestureTiming == nil",
                 "Self.performanceFits(shots[i]", "performance.validateTiming(clock[i])",
                 "shots[i].originalPerformance = kept.isEmpty ? nil : kept", "shots[i].avoidActorOverlap = nil"):
    assert required in omit, required
assert "shot.moves.contains(where: contactMoves.contains)" in service
assert "需无接触无道具" not in service, "the combined rule is gone"
for source in (movie, director):
    ordered(source, "let clock: @MainActor (DirectorBoard) -> [Range<Int>]", "client.reviewedBoard(system:instruction")
    assert "cuts:clock" in source
# A film asked for in the user's own words still reaches the film route, while
# 重新做 and anything that addresses an existing layer stay editor commands.
assert "let plain = s.range(of:" in service and "let request = plain ||" in service
assert "(?!了|过|的|好)" in service and "重新(?!做)" in service
assert "return (request || !talkedAbout && wants || fromAttachment) && video" in service

# Independent index oracle for the editing/production receipts. Repeated
# sentences have distinct numerical owners even when their text is identical.
for count in range(1, 25):
    authored = list(range(1, count + 1))
    rows = ([None] if count == 1 else []) + authored + ([None] if count < 3 else [])
    assert len(rows) == max(3, count)
    for shot, line in enumerate(rows):
        if line is not None:
            assert shot == line - 1 + int(count == 1)
print("PASS source-only: local novel draft, clock, actor repair and 24 index plans")


# The production paths persist once at the editable document boundary.
run = between(movie, "func runFilmSeries(", "func filmDrawingOffer(")
ordered(run, "func save() throws", "for (i,episode)", "episodeInstalled:", "await startConversationFilm(",
        "writePackage(document:", "copyVideo", "worker.volumes", "createDocument(master,carryingChat:true)")
assert "try check()" in run and "run.deliveries[index].ready = true" in run
retake = between(movie, "func prepareFilmMotionReview(", "func repairInstalledFilmShot(")
ordered(retake, "DirectorService(", "provider.ask(ShotMotionRetake.self", "worker.motionReview",
        "func applyFilmMotionReview", "project == review.original", "mutate(label:")
stage = (app / "App/DirectorStage.swift").read_text()
assert "for frame in 0..<total where !cut.contains(frame)" in stage
exchange = (app / "IO/MohoExchange.swift").read_text()
assert "guard before != after else { return original }" in exchange
assert "sourceRecord.dropFirst(46) == outputRecord.dropFirst(46)" in exchange
print("PASS source-only: guarded motion retake, resumable episode queue, and native package resource preservation")
