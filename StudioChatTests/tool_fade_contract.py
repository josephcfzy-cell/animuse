"""Source-only gates + independent timing/alpha oracle. Never launches Swift or a model."""
from pathlib import Path
from fractions import Fraction
import math
import re

root = Path(__file__).resolve().parents[1]
src = (root / "Animuse/App/StudioToolSession.swift").read_text()
host = (root / "StudioChatTests/ToolSession26.swift").read_text()
directory = (root / "Animuse/AI/StudioDirectory.swift").read_text()
assert 'chat.toolCrossfade' in directory
grammar = re.search(r'match\(#"(两层\(线性.*?交叉淡化.*?)"# \+ duration,t\)', src)[1]
seconds = re.search(r'let duration = #"(.*?)"#', src)[1]
pattern = re.compile(grammar + seconds)
for style in ("", "线性", "柔和"):
    for duration in ("0.05", "1", "2.001", "12"):
        phrase = f"两层{style}交叉淡化 持续{duration}秒"
        assert pattern.fullmatch(phrase).groups() == (style, duration)
        assert not pattern.fullmatch(phrase + "隐藏它")
for phrase in ("两层弹跳交叉淡化 持续1秒", "交叉淡化 持续1秒", "两层交叉淡化 持续0.0001秒"):
    assert not pattern.fullmatch(phrase)
auth = src.split(grammar, 1)[1].split('operations.append(.crossfade', 1)[0]
assert 'operations == [Operation.layer(1),.layer(2)]' in auth and 'bounded(m[2])' in auth
assert 'case .crossfade: return "crossfade_layers"' in src
assert 'if case .crossfade = request.operations.last, !verifiedFade' in src
stage = src.split('private func fadeOptions', 1)[1].split('private var pendingSwap', 1)[0]
for token in ('!t.isDiscrete', '!t.isMuted', 't.modifier == nil', '$0.motion == nil', 'slot == 1 || at == 0',
              'options.filter { $0 == k.easing.rawValue }', 'PreparedPlan(step,project:seed,at:at)',
              'actual.update(id:start.id,easing:curve)', 'guard next == allowed', 'try Task.checkCancellation()',
              'pose.effectiveOpacity(a)', 'pose.effectiveOpacity(b)', 'verifiedFade = true'):
    assert token in stage, token
run = src.split('mutating func run(_ op:Operation', 1)[1].split('case .crossfade(let duration,let choice):', 1)[1].split('case .swapPositions(', 1)[0]
assert 'curves.contains(raw)' in run and 'readLayers == [1,2]' in run
for key in ('slot','partner_slot','duration_s'):
    assert f'Self.number(args,"{key}")' in run
loop = src.split('func runStudioToolSession(', 1)[1]
for gate in ('try stage.run(', 'try await stage.verifyFade()', 'try current()', 'try stage.sealed()',
             'review.proposed == stage.draft', 'pendingStudioReview = review'):
    loop = loop.split(gate, 1)[1]
fixtures = host.split('let fadePrompt =', 1)[1].split('let swapPrompt =', 1)[0]
for token in ('StudioDispatch.Wire.completions,.messages,.responses', 'await vm.sendChat(fadePrompt)',
              'vm.undo()', 'ProjectFile.decode(', '"wrong-curve"', '"curve"', 'network(0)', 'network(2)', 'network(3)'):
    assert token in fixtures

# Rational timestamps and cubic Bézier control polygons as an oracle, not
# application output. Check that no presented frame is missed when exact
# frame boundaries turn into inexact Double seconds, including at 599 s.
def de_casteljau(t, values):
    while len(values) > 1:
        values = [(1-t)*a + t*b for a,b in zip(values,values[1:])]
    return values[0]

def incoming(x, smooth):
    if not smooth:
        return x
    if x <= 0.5:
        return de_casteljau(2*x, [0,0,0,0.5])
    return de_casteljau(2*x-1, [0.5,1,1,1])

pairs = 0
worst = 0
for fps in (Fraction(24), Fraction(25), Fraction(120), Fraction(24000,1001), Fraction(30000,1001), Fraction(60000,1001)):
    for origin in [Fraction(0), Fraction(1,3), Fraction(127,1)/fps, Fraction(598), Fraction(int(598*fps),1)/fps]:
        for span in (Fraction(5,100),Fraction(1,10),Fraction(801,1000),Fraction(1),Fraction(1001,1000)):
            if not 2 <= span*fps <= 120: continue
            first = math.ceil(float(origin)*float(fps) - 1e-8)
            last = math.floor((float(origin)+float(span))*float(fps) + 1e-8)
            assert first <= math.ceil(origin*fps) and last >= math.floor((origin+span)*fps)
            points = [Fraction(i)/fps for i in range(first,last+1)]
            points += [origin + span * i / 4 for i in range(5)]
            for t in points:
                u = min(1,max(0,(float(t)-float(origin))/float(span)))
                exact = min(1,max(0,float((t-origin)/span)))
                for smooth in (False,True):
                    q = incoming(exact,smooth)
                    a = incoming(1-exact,smooth)
                    assert abs(q+a-1) < 1e-12 and 0 <= q <= 1
                    got = u if not smooth else (4*u*u*u if u < .5 else 1-(-2*u+2)**3 / 2)
                    worst = max(worst,abs(got-q))
                    pairs += 1
assert worst < 1e-7
# Complementary key values are not a guarantee about over-composited pixels.
assert .5 + (1-.5)*.5 == .75
assert incoming(.25,True) == .0625 and incoming(.25,False) == .25
print(f"PASS source-only fade gates; {pairs} independent envelope samples, max timing error {worst:.3g}")
