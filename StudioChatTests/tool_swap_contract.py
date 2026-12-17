"""No Swift/tool/network execution. Source gates + independent 2-D segment oracle."""
from pathlib import Path
import math
import random
import re

root = Path(__file__).resolve().parents[1]
source = (root / "Animuse/App/StudioToolSession.swift").read_text()
test = (root / "StudioChatTests/ToolSession26.swift").read_text()
grammar = re.search(r'match\(#"(两层绕行换位.*?)"# \+ duration,t\)',source)[1]
duration = re.search(r'let duration = #"(.*?)"#',source)[1]
pattern = re.compile(grammar+duration)
assert 'operations == [Operation.layer(1),.layer(2)]' in source
assert 'case .swapPositions: return "swap_layer_positions"' in source
for gap in range(257):
    for span in ("0.10","1","2.001","12"):
        text = f"两层绕行换位 至少相隔{gap}像素 持续{span}秒"
        assert pattern.fullmatch(text).groups() == (str(gap),span)
        assert not pattern.fullmatch(text+"隐藏它")
for item in ["-1","1.5","1000","256px","三"]:
    assert not pattern.fullmatch(f"两层绕行换位 至少相隔{item}像素 持续1秒")
run = source.split("mutating func run(_ op:Operation",1)[1].split("case .camera:",1)[0]
for token in ["slot","partner_slot","duration_s","gap_px"]:
    assert f'Self.number(args,"{token}")' in run
assert 'data["allowed_turns"] = route.turns.sorted()' in run
assert "swap.turns.contains(turn)" in run and "readLayers == [1,2]" in run
assert "if case .swapPositions = request.operations.last, !verifiedSwap" in source
assert "let result = PreparedPlan(step,project:draft,at:at)" in source.split("private mutating func stageSwap",1)[1]
assert "guard allowed == next" in source
assert "guard centers[0].distance(to:centers[1]) >= required" in source
assert "turn" in test and "await vm.sendChat(swapPrompt); network(3)" in test
body = source.split("func runStudioToolSession(",1)[1]
for part in ("try stage.run(", "try await stage.verifySwap()", "try current()", "try stage.sealed()", "review.proposed == stage.draft", "pendingStudioReview = review"):
    body = body.split(part,1)[1]
for token in ["partner","turn","gap","duration","coordinates","approval","repeat-id","index-type"]:
    assert f'"{token}"' in test.split('let swapPrompt =',1)[1].split("let followPrompt =",1)[0]

def dist_origin(a,b):
    """Closest point on the segment between complex endpoints."""
    move = b-a
    t = min(1,max(0,-(a.conjugate()*move).real/(abs(move)**2)))
    return abs(a+t*move)

def turns(A,B,w,h,W,H,gap):
    D = B-A
    d = abs(D)
    r = (math.hypot(w,h)+math.hypot(W,H))/2 + gap
    if d <= r+.0001: return {}
    offset = (r+.0001)*d/math.sqrt((d-r-.0001)*(d+r+.0001))
    def inside(z,w,h):
        return w/2 <= z.real <= 256-w/2 and h/2 <= z.imag <= 192-h/2
    results = {}
    for turn in (-1,1):
        middle = (D + turn*1j*D*offset/d)/2
        if not all(inside(z,w,h) for z in (A,A+middle,B)): continue
        if not all(inside(z,W,H) for z in (B,B-middle,A)): continue
        # Do not assume the minimum occurs at the midpoint or on an integer frame.
        relative = [A-B,A+middle-(B-middle),B-A]
        for a,b in zip(relative,relative[1:]):
            assert r <= dist_origin(a,b) < r+.000101
        assert dist_origin(A-B,B-A) < 1e-8  # a naive straight exchange collides
        results[turn] = middle
    return results

turnset = turns(80+52j,210+155j,26,26,40,40,8)
assert len(turnset)==2 and (80+52j+turnset[-1]).imag < (210+155j-turnset[-1]).imag
assert set(turns(50+45j,206+45j,26,26,40,40,8)) == {-1}
rnd = random.Random(101)
counts = [0,0,0]
for _ in range(30000):
    pts = [complex(rnd.uniform(0,256),rnd.uniform(0,192)) for _ in range(2)]
    sizes = [rnd.uniform(3,52) for _ in range(4)]
    choices = turns(*pts,*sizes,rnd.randint(0,48))
    counts[len(choices)] += 1
assert min(counts)>20
print("PASS source-only exchange: 1028 grammar combinations; 30000 geometry pairs (0/1/2 valid turns):", counts)
