"""Source wiring and independent transfer-clock / affine IK checks, not a Swift run."""
from fractions import Fraction
from math import ceil, hypot
from pathlib import Path

root = Path(__file__).resolve().parents[1]
stage = (root / "Animuse/App/DirectorStage.swift").read_text(encoding="utf-8")
for fragment in (
    "let exchange = shot.handoffSpan(cut)",
    "phase.lowerBound == span.upperBound+1",
    "try lockDrawnHandshake(exchanging,cut:phase,in:&p,handoff:(actor,.give),settledFront:true)",
    'guard !pose.isVisible(source),!pose.isVisible(settled) else',
    "progress(stamp.time,clock:clock) >= 0.5-1e-9 ? receiver : settled",
    "palm(source,in:prim).distance(to:bridgePalm(in:start)) <= 0.25",
    "palm(settled,in:front).distance(to:bridgePalm(in:end)) <= 0.25",
    "placement.apply(take.prop.pivot).distance(to:expected)<1e-4",
    "phase >= 0.45 && phase <= 0.58",
    "try contact(takes.source,cut.lowerBound..<takes.span.lowerBound,prim)",
    "try contact(takes.settled,takes.span.upperBound..<transferEnd,contactPose)",
    "try contact(takes.receiver,transferStart..<cut.upperBound,contactPose)",
    "if let action = cue.handoff,!cue.turnHandoff",
    "p.layers[i] = item",
):
    assert fragment in stage, fragment
final_stage = stage.index("let alternates = try installActorAngles")
assert final_stage < stage.index("_ = try handoffNotes(",final_stage)
install = stage.index("private static func installActorAngles")
assert stage.index("lockDrawnHandshake(exchanging",install) < stage.index("try bakeTurnHandoff(board,shot:i",install)

samples = 0
# Count all exposed frames exactly, without using a floating implementation.
# Sample different absolute start times; exactly 48 frames must remain
# after the active morph and one neutral settled exposure.
for start in (48,96,199,732):
    for length in range(70,min(1440-start,420)+1):
        stop = start + length
        phase = range(start+22,stop)
        total = len(phase)-1
        shared = range(phase.start+ceil(Fraction(45*total,100)),phase.start+(58*total)//100+1)
        f = phase.start+len(phase)//2
        cuts = (range(start,start+3),range(start+3,start+21),range(start+21,f),range(f,stop))
        assert len(phase) >= 48 and f-1 not in cuts[3] and f in shared
        assert sum(map(len,cuts)) == length and cuts[2].start < phase.start
        # Neither stored hand track may claim a hidden bridge palm.
        bound_hands = (cuts[0], range(start+21,shared.stop), range(shared.start,stop))
        assert not any(set(cuts[1]) & set(r) for r in bound_hands)
        for frame in (f-1,f,f+1):
            assert (frame>=f) == (Fraction(frame-phase.start,total)>=Fraction(1,2))
            samples += 1

# World-space shoulders already include the uniform scale; the reachable
# wrist annuli must be converted to the same units before choosing contact.
# Independently reconstruct exact source-space reach from the world mark.
reach = 0
for a in (.58,.83,1.,1.2,1.65,1.95):
    for b in (.58,.83,1.,1.2,1.65,1.95):
        local_a, local_b = (33,120),(22,105)
        for span in range(88,280,4):
            lo = max(local_a[0]*a,span-local_b[1]*b)
            hi = min(local_a[1]*a,span-local_b[0]*b)
            if lo >= hi:
                continue
            mark = (hi+lo)/2
            wa = hypot(mark/a,0)
            wb = hypot((span-mark)/b,0)
            assert local_a[0] < wa < local_a[1] and local_b[0] < wb < local_b[1]
            reach += 1
assert reach > 1000
print(f"PASS engine source only: {samples} transfer-clock probes, {reach} scaled native wrist annuli.")
