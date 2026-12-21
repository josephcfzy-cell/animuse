"""Non-building source checks plus independent clock and moving-pivot math.
No Swift, application, API or production renderer is executed here.
"""
from fractions import Fraction
from itertools import product
from pathlib import Path
import cmath
import math
import re

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / "Animuse/App/StudioToolSession.swift").read_text()
host = (ROOT / "StudioChatTests/ToolSession26.swift").read_text()
directory = (ROOT / "Animuse/AI/StudioDirectory.swift").read_text()
assert '"chat.toolStaggerNods"' in directory
grammar = re.search(r'match\(#"(两层\(利落.*?错峰点头.*?)"#,t\)',source)[1]
pattern = re.compile(grammar)
example = re.search(r'Agent：工具对话：检查图层《甲头》；检查图层《乙头》；([^"]+)',directory)[1]
assert pattern.fullmatch(example.replace("，"," ")).groups() == ("","顺","12","逆","8","4","24")
phrases = 0
for style,d1,d2,a,b,delay,span in product(
        ["","利落","舒展"],["逆","顺"],["顺","逆"],[1,8,35],[1,12,35],[1,4,24],[6,23,96]):
    text = f"两层{style}错峰点头 {d1}时针{a}度 {d2}时针{b}度 错开{delay}帧 各{span}帧"
    assert pattern.fullmatch(text).groups() == (style,d1,str(a),d2,str(b),str(delay),str(span))
    for bad in [text+"隐藏它",text.replace("时针",""),text.replace("度","弧度"),text.replace("帧","秒")]:
        assert not pattern.fullmatch(bad)
    phrases += 1
auth = source.split(grammar,1)[1].split("operations.append(.staggerNod",1)[0]
for token in ["operations == [Operation.layer(1),.layer(2)]","(1...35).contains(a)",
              "(1...35).contains(b)","(1...48).contains(delay)","(6...96).contains(span)","delay+span <= 120"]:
    assert token in auth
assert "case .staggerNod = request.operations.last, !verifiedNod" in source
assert 'case .staggerNod: return "stagger_layer_nods"' in source
window = source.split("private func nodWindow",1)[1].split("private var pendingCurves",1)[0]
for token in ["draft == original", "clock.seconds(first)-at", "clock.seconds(cue.peak($0)) >= 0.05",
              "branch.isSubset(of:local)","branch.isDisjoint(with:maskSources)",
              "!branch.contains(request.slots[2-slot])","!t.isDiscrete, !t.isMuted, t.modifier == nil",
              "$0.motion == nil && $0.time < at-1e-8", "PreparedPlan(step,project:draft,at:at)",
              "ids.insert(key.id).inserted","abs(key.time-time) < 1e-8","abs(key.value-value) < 1e-8",
              "guard allowed == next","try Task.checkCancellation()","Pose(project:original,time:t)",
              "Pose(project:draft,time:t)","zip(expected.array,new.array)","verifiedNod = true"]:
    assert token in window, token
run = source.split("mutating func run(_ op:Operation",1)[1].split("case .staggerNod(let cue):",1)[1].split("case .crossfade(",1)[0]
for key in ("slot","partner_slot","degrees","partner_degrees","delay_frames","span_frames"):
    assert f'Self.number(args,"{key}")' in run
for token in ("remaining.isEmpty","readLayers == [1,2]","nod.cue == cue","nod.rhythms.contains(rhythm)"):
    assert token in run
flow = source.split("func runStudioToolSession(",1)[1]
for gate in ("try stage.run(","try await stage.verifyNod()","try current()","try stage.sealed()",
             "review.proposed == stage.draft","pendingStudioReview = review"):
    flow = flow.split(gate,1)[1]
fixtures = host.split("let nodPrompt =",1)[1].split("let fadePrompt =",1)[0]
for token in ("StudioDispatch.Wire.completions,.messages,.responses","await vm.sendChat(nodPrompt)",
              "network(0)", "network(3)", "ProjectFile.decode(", "vm.undo()", '"nod-unavailable"',
              '"nod-sign"','"nod-offset"','"nod-span"', "vm.revision += 1","vm.finishStudioReview(review,apply:false)"):
    assert token in fixtures, token

# Compare a normalized, analytic timeline to two actual encoded legs in
# simulated Double seconds. Use complex rotations, an off-origin pivot,
# and a translated/sheared parent, NOT the app's affine implementation.
def envelope(x):
    return (4*x**3 if x<0.5 else 1-4*(1-x)**3)

def local(point, degrees, pivot):
    return pivot + (point-pivot)*cmath.exp(1j*math.radians(degrees))

def parent(z, frame):
    return complex(z.real+0.19*z.imag+frame/12,-0.25*z.real+1.1*z.imag-7)

worst, count, filtered, turns = 0, 0, 0, 0
for rate in (Fraction(24),Fraction(120),Fraction(24000,1001),Fraction(30000,1001),Fraction(60000,1001)):
    for first,delay,span,divisor in product([0,31,int(rate*594)],[1,4,24],[6,7,12,15,18,23,24,65,96],[2,3]):
        peak = span//divisor
        if peak/rate < Fraction(1,20):
            filtered += 1
            continue
        turns += 1
        for offset,deg in [(0,12),(delay,-8)]:
            f0 = first+offset
            t0,tm,t1 = [float(f/rate) for f in [f0,f0+peak,f0+span]]
            assert abs(t0+float(peak/rate)-tm)<1e-8 and abs(tm+float((span-peak)/rate)-t1)<1e-8
            for f in range(first-1,first+delay+span+2):
                t = float(f/rate)
                if t < t0 or t >= t1:
                    measured = 0
                elif t < tm:
                    measured = deg*envelope((t-t0)/(tm-t0))
                else:
                    measured = deg*(1-envelope((t-tm)/(t1-tm)))
                phase = max(0,min((f-f0)/peak,(f0+span-f)/(span-peak)))
                expected = deg*envelope(phase)
                assert min(0,deg)-1e-9 <= measured <= max(0,deg)+1e-9
                if f <= f0 or f >= f0+span:
                    assert measured == 0
                elif f == f0+peak:
                    assert measured == deg
                pivot = 319 + 793j
                for point in (pivot,pivot+97-264j):
                    observed = parent(local(point,3.7+measured,pivot), f)
                    target = parent(local(local(point,expected,pivot),3.7,pivot), f)
                    worst = max(worst,abs(observed-target))
                    count += 1
assert worst < 1e-6 and filtered and turns
print(f"PASS source-only nod: {phrases} grammar examples, {turns} timing windows, "
      f"{filtered} sub-50ms exclusions, {count} moving-pivot probes; max error {worst:.3g}px")
