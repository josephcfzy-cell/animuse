"""Source boundary and independent arithmetic only; no native runtime."""
from math import cos, exp, isclose, pi, sin
from pathlib import Path
import random
import re

root = Path(__file__).resolve().parents[1]


def ordered(path, *tokens):
    text = (root / path).read_text(encoding="utf-8")
    offset = 0
    for token in tokens:
        offset = text.index(token, offset) + len(token)


ordered("Animuse/Core/RigidStage.swift", "static func writable", "keys.allSatisfy({ $0.motion == nil })")
ordered("Animuse/Core/SpringFollow.swift", "func effectiveWind", "$0.start <= frame && frame < $0.stop", "effectiveWind(atIntervalStarting:f-1)")
ordered("Animuse/App/StudioToolSession.swift", "private var claimsSpringGust", "private var literalSpringGust",
        "literalSpringGust?.actions == plan.actions", "else if claimsSpringGust ||", "exact.actions == parsed.actions")
ordered("Animuse/App/StudioToolSession.swift", "private func replayWindow", "opening.value == closing.value",
        "left.value != right.value", "private mutating func stageReplay", "actual.keys[i].curveWindow",
        "guard allowed == candidate", "mutating func verifyReplay", "if case .replayRotation = request.operations.last, !verifiedReplay")
ordered("Animuse/App/DirectorArt.swift", "struct PupilTravel", "ring.allSatisfy", "shape.strokeHex", "guard travel >= 0.5")
ordered("Animuse/App/FilmAgentStory.swift", "func keyDrawnPupil", "travel.firstShape", "try track.validate(for:art)", 'eye.tags.append("film-pupil")')
ordered("Animuse/App/DirectorStage.swift", "static func throwNotes", "let release", "let a = try mark", "let expected:Vec2",
        "actual.distance(to:expected)", "cue.arc?.lift")
ordered("Animuse/App/AppModel+FilmAgent.swift", "try board.checkThrowRequest", "let pupilKeys =", "try DirectorStage.throwNotes")

board = (root / "Animuse/App/ProductionAgent.swift").read_text()
low, high = map(int, re.search(r'var lift:Double { self == \.low \? (\d+) : (\d+) }', board).groups())
samples = 0
r = random.Random(913)

# Test the equivalent quadratic Bezier witness and the stage chord expression.
for span in range(47, 601):
    pad = (span * 22 + 50) // 100
    assert 0 < pad < span - pad and span - 2 * pad >= 26
    for h in (low, high):
        a, b = r.uniform(300, 800), r.uniform(300, 800)
        handle = (a + b) / 2 - 2 * h
        for i in range(17):
            u = i / 16
            stage = a + (b-a) * u - 4*h*u*(1-u)
            bezier = a*(1-u)**2 + 2*handle*u*(1-u) + b*u**2
            assert isclose(stage, bezier, rel_tol=0, abs_tol=1e-10)
            samples += 1
        assert isclose((a+b)/2 - (a/4+handle/2+b/4), h, abs_tol=1e-10)

# Independent critical-damping response to local wind steps on rational frames.
for fps in (24, 25, 24000/1001, 30000/1001, 60, 120):
    start, stop, omega, accel = 12, 36, 6, 180
    k = omega*omega
    def response(t):
        return 0 if t <= 0 else accel/k * (1-(1+omega*t)*exp(-omega*t))
    result = [response((f-start)/fps)-response((f-stop)/fps) for f in range(int(fps*8)+1)]
    assert all(x == 0 for x in result[:start+1])
    assert result[start+1] > 0 and result[stop] > 0
    assert abs(result[-1]) < 1e-9
    samples += len(result)

# A safe inset bounds all whole-shape translations, including interpolated pairs.
for i in range(3000):
    w, h = r.uniform(18, 140), r.uniform(10, 70)
    cx, cy = r.uniform(-w*.15,w*.15), r.uniform(-h*.15,h*.15)
    rad = min(6,w*.14,h*.18,w/2-abs(cx)-1.5,h/2-abs(cy)-1.5)
    assert rad > 0
    for j in range(8):
        a, b = r.random()*2*pi, r.random()
        u = (cx+b*rad*cos(a),cy+b*rad*sin(a))
        assert abs(u[0])+1.5 <= w/2 + 1e-10 and abs(u[1])+1.5 <= h/2 + 1e-10
        samples += 1

# Closed relative rotation replay keeps both seams and held exterior identical.
for _ in range(4000):
    first, peak, base, scale = r.uniform(-65,65),r.uniform(-65,65),r.uniform(-65,65),r.choice((-1,1))*r.uniform(.25,1.25)
    source = [first,peak,first]
    target = [base+scale*(v-first) for v in source]
    assert target[0] == target[2] == base
    for j in range(2):
        u = r.random()
        authored = source[j]*(1-u)+source[j+1]*u
        pasted = target[j]*(1-u)+target[j+1]*u
        assert isclose(pasted-base,scale*(authored-first),abs_tol=1e-10)
        samples += 1
print(f"PASS source links and {samples:,} independent math samples; no Swift/API/device.")
