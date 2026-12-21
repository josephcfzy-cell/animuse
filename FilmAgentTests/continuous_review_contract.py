"""Independent exposure arithmetic + inspection wiring, not a native render/API test."""
from fractions import Fraction as Q
from pathlib import Path
from random import Random

root = Path(__file__).resolve().parents[1]
source = (root / "Animuse/App/ProductionAgent.swift").read_text()
stage = (root / "Animuse/App/DirectorStage.swift").read_text()
app = (root / "Animuse/App/AppModel+FilmAgent.swift").read_text()
sheet = (root / "Animuse/UI/DirectorSheet.swift").read_text()
wire = (root / "Animuse/AI/CloudWire.swift").read_text()
native = (root / "NativeTests/ProductionAgentTests.swift").read_text()


def between(text, a, b):
    return text.split(a, 1)[1].split(b, 1)[0]


def ordered(text, *needles):
    pos = 0
    for needle in needles:
        pos = text.index(needle, pos) + len(needle)


# Connect the production, review and wire clocks without running those layers.
window = between(source, "struct EventWindow: Equatable", "    static func reactionFrames")
ordered(window, "guard cut.count >= 3, cut.contains(anchor)", "min(anchor > cut.lowerBound ? anchor-1 : anchor,cut.upperBound-3)",
        "[first,first+1,first+2]", "image \\(i+1) = F\\(frame)", "obscured or unreadable", "Do not infer motion outside these frames")
ordered(source, "func handoffFirstReceiver(", "let active=handoffSpan(cut)", "active.lowerBound+active.count/2")
ordered(window, "cut.count >= 48", "shot.handoffFirstReceiver(cut)", "span*DirectorBoard.Handoff.receiverReleasePercent+99",
        "DirectorBoard.actorTurnSpan(cut).upperBound", "DirectorStage.flightFrames(cut).arrival", "shot.reactionWindow(cut)", "anchor:window.peak")
assert "static let receiverReleasePercent = 68" in source and "Double(Self.receiverReleasePercent)/100" in source
assert "time >= (first+last)/2 ? 1-cue.holder" in stage
assert "visible.setKey(time:clock.seconds(span.upperBound),value:1)" in stage
assert "(0.22*Double(cut.count-1)).rounded()" in stage

inspect = between(source, "    func inspectVisual(", "    func repairVisualAssets(")
ordered(inspect, "let cuts = board.cuts(seconds)", "samplingPlan(shots:board.shots,cuts:cuts",
        "dialogueFrames.allSatisfy", "var sentFrames=Set<Int>()", "for i in cuts.indices",
        "try Task.checkCancellation()", "try authorize?()", "let reference = dialogueFrames.isEmpty ? plan[i].reference : nil",
        "exchange.frames(in:cuts[i],voice:dialogueFrames[i])", "let voice = dialogueFrames[i]",
        "DirectorVisualReview.turnHandoffFrames(shot,cut:cuts[i])", "reference == nil, let window=",
        "frames = window.frames", "if plan[i].frames != nil", "(1...3).contains(frames.count)", "frames == Set(frames).sorted()",
        "owned.allSatisfy(cuts[i].contains)", "reference.map({ frames.first == $0 && $0 < cuts[i].lowerBound })",
        "sentFrames.isDisjoint(with:frames)", "try await render(frames)", "try Task.checkCancellation()", "try authorize?()",
        "images.count==frames.count,images.allSatisfy", "sentFrames.formUnion(frames)", "event?.caption",
        "reviewPNGs:images", "checked(expected:[i+1]", "try authorize?()", "result.append(contentsOf:review.shots)")
assert inspect.count("try await ask(DirectorVisualReview.self") == 1
assert "guard input.reviewPNGs.count <= 3" in wire and "768*1024" in wire
assert "let attempts = type == DirectorBoard.self || drawing ? 3 : 2" in source
ordered(app, "let reusedAssembledArt = isEpisode", "let pixelReview=visualConsent.enabled && !reusedAssembledArt",
        "var visualSamples: Int? = pixelReview", "if pixelReview && !cachedVisualApproved",
        "try await reviewer.inspectVisual", "if pixelReview && hasSpeech")
assert "if visualReview {" in sheet
assert "struct EventWindow" not in between(source, "static func actingFrames", "static func samplingPlan")
assert "func testVisualConsecutiveWindowsUseNativeTransitionAndStayInsideCut()" in native

# Reference selection brute forces legal three-frame start positions.
def expected(first, end, anchor):
    if end-first < 3 or not first <= anchor < end:
        return []
    starts = range(first, end-2)
    best = min(starts, key=lambda p: abs((p+1)-anchor))
    return list(range(best,best+3))


def select(first, end, anchor):
    if end-first < 3 or not first <= anchor < end:
        return []
    start = min(anchor-1 if anchor > first else anchor, end-3)
    return [start,start+1,start+2]


count = 0
for start in [0, 59, 700, 1391]:
    for span in range(57):
        end = start+span
        for anchor in range(start-2,end+3):
            got = select(start,end,anchor)
            assert got == expected(start,end,anchor)
            assert not got or (anchor in got and all(start <= f < end for f in got))
            count += 1

# Odd/even cuts, absolute offset, and talk-driven retiming should keep the
# handoff's confirmed transition bracket and the other stage clocks intact.
rng = Random(12)
for _ in range(3500):
    n=rng.randint(48,600)
    a=rng.randint(0,1440-n)
    b=a+n
    span=n-1
    # Find the first exposed frame at/after the true rational midpoint.
    midpoint = (Q(a,24)+Q(b-1,24))/2
    owner = a+(span+1)//2
    assert Q(owner-1,24) < midpoint <= Q(owner,24)
    # The native pose compares Double timestamps. Even floating rounding at a
    # mathematically exact midpoint cannot move the handoff outside this window.
    float_midpoint = (a/24+(b-1)/24)/2
    first_actual = next(f for f in range(owner-1,owner+2) if f/24>=float_midpoint)
    assert first_actual in select(a,b,owner) and first_actual-1 in select(a,b,owner)
    withdrawal = a+(span*68+99)//100
    assert Q(withdrawal-1-a,span)< Q(68,100)<=Q(withdrawal-a,span)
    contact = b-1-int(Q(span*22,100)+Q(1,2))
    assert a+1 < contact < b-1
    turn = a+21
    assert select(a,b,turn) == [turn-1,turn,turn+1]
    phases=sorted(rng.sample(range(101),4))
    peak = a+(span*phases[1]+50)//100
    assert abs(Q(peak-a,span)-Q(phases[1],100)) <= Q(1,2*span)
    for anchor in (owner,withdrawal,contact,turn,peak):
        assert select(a,b,anchor)==expected(a,b,anchor)
        count += 1

print(f"PASS source + independent clocks: {count:,} consecutive-frame windows; existing image/attempt cap and authorization unchanged. No Swift/Metal/API.")
