"""Source wiring and independent retarget math only. No device, Swift or model."""
from pathlib import Path
from fractions import Fraction as Q
from math import ulp
import re

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text(encoding="utf-8")

grammar = read("Animuse/AI/StudioWorkspacePhrases.swift")
parts = grammar.split("let relative = source.hasPrefix(StudioWorkspace.rigRelativeCommand)")[1]
name, axis, interval = re.findall(r'let (?:name|axis|frames) = #"(.*?)"#', parts.split("if source.hasPrefix(StudioWorkspace.rigTakeCommand)")[0])
pattern = re.compile("相对粘贴实例轴段" + r"\s+" + name + r"\s+到\s*" + name + r"\s+原(骨|层)\s*" + name + r"\s+" + axis + interval + "保留段外")
goals = re.findall(r"Agent：(相对粘贴实例轴段[^\n]*)", read("docs/LIVE-RIG-REFERENCES.md"))
assert {pattern.fullmatch(p)[5] for p in goals} >= {"双轴位移","双轴缩放","旋转"}
for goal in goals:
    for bad in [goal+"；改别的角色", goal.replace("保留段外","替换此轴"), goal.replace("8帧","8.25帧")]:
        assert not pattern.fullmatch(bad)
assert '!m[5].hasPrefix("双轴") || relative' in grammar
assert {(pattern.fullmatch(p)[3],pattern.fullmatch(p)[5]) for p in goals} >= {
    ("骨","双轴位移"),("骨","双轴缩放"),("层","双轴位移"),("层","双轴缩放"),("层","不透明度")
}

workspace = read("Animuse/AI/StudioWorkspace.swift")
core = read("Animuse/Core/LinkedScenes.swift")
agent = read("Animuse/App/StudioToolSession.swift")
ui = read("Animuse/UI/SceneReferencesView.swift")
test = read("StudioChatTests/LiveRigCreation.swift")
contract = "- link_live_rig: " + workspace.split('case .rig: return "')[2].split('"')[0]
assert len(contract.encode()) <= 620, "Avoid a new API round trip for an existing rig edit."
for hint in ("bone.xy","bone.scaleXY","layer.xy","layer.scaleXY"):
    assert hint in contract and hint in test
assert '!paired || a.shape == "paste_relative_span"' in workspace
assert "paired:transfer.paired" in workspace and "paired:requested.paired" in agent
assert "relative:review.relative,paired:review.paired" in ui
assert "paired:paired,in:&draft" in read("Animuse/App/AppModel+References.swift")
assert "guard relative, preserveOutside, let partner = axis.relativePartner" in core
assert "to:horizontal,source:source,axis:partner" in core
assert "anchor * (value / baseline)" in core
assert "actual.value * first.value" in agent and 'details["paired_axis"] = secondAxis' in agent
assert "guard offered.contains(\"inspect_rig_take\")" in agent
assert 'call.name == "inspect_rig_take" && output["verified"] as? Bool == true' in agent
assert "liveRigPairedChat(p,donor:donor" in test and 'witness?["outside_unchanged"]' in test

# Same original UUID, not just compatible FK names, for all layer modes.
resolver = core.split("static func relativeRigDestination(")[1].split("func skeleton(")[0]
assert resolver.index("if case .layer = axis") < resolver.index("let original = p.bone(source)")
assert "mayTransferRigTake(donor,to:target), donor.layers[source] != nil" in resolver
assert "target.layers[source] != nil, p.layer(source) != nil" in resolver
assert "case .layer(let channel): return channel.rigOverrideRange" in core
assert "case .layer(.x): return .layer(.y)" in core
assert "case .layer(.scaleX): return .layer(.scaleY)" in core
assert "return restored == before" in agent and "lead == draft.layer(a)" in agent
assert 'details["same_source_layer"] = true' in agent and 'details["other_layer_channels_unchanged"] = true' in agent
assert "liveRigRelativeLayerChat(p,donor:donor" in test and "relativeRigDestination(from:a,to:b" in test

# Two independently timed native channels through a parent with arbitrary
# rotation: unequal X/Y peaks remain at different instants. Compare mapping
# a whole curve with mapping just its control values. A hold is left-closed.
def at(keys, frame, ease):
    t, values = keys
    if frame <= t[0]:
        return values[0]
    if frame >= t[-1]:
        return values[-1]
    i = 0 if frame < t[1] else 1
    u = (frame - t[i]) / (t[i+1] - t[i])
    a, b = values[i:i+2]
    return a + (b-a) * ease[i](u)

curves = [lambda t:t, lambda t:t**3, lambda t:1-(1-t)**3,
          lambda t:t*t*(3-2*t), lambda t:Q(0)]
cases = [
    ([Q(20), Q(-10), Q(10)], Q(-100), 14, False),
    ([Q(-2), Q(6), Q(2)], Q(30), Q(41,2), False),
    ([Q(1), Q(3,2), Q(5,4)], Q(1,2), 14, True),
    ([Q(5,4), Q(5,8), Q(5,4)], Q(3,2), 20, True),
    ([Q(1200), Q(1220), Q(1240)], Q(-400), 14, False),
    ([Q(450), Q(810), Q(490)], Q(-300), 16, False),
    ([Q(4), Q(6), Q(5)], Q(1,2), 14, True),
    ([Q(4,10), Q(92,100), Q(6,10)], Q(1,10), 18, False),
]
count = 0
for rate in (Q(24),Q(24000,1001),Q(30000,1001),Q(60000,1001),Q(120)):
    for values, anchor, crest, ratio in cases:
        source_frames = [Q(8),Q(crest),Q(28)]
        shifted_frames = [t+28 for t in source_frames]
        source = ([t/rate for t in source_frames],values)
        shifted = ([t/rate for t in shifted_frames],
                   [anchor*(v/values[0]) if ratio else anchor+(v-values[0]) for v in values])
        for first in curves:
            for second in curves:
                timings = (first, second)
                for quarter in range(81):
                    t = (Q(36)+Q(quarter,4))/rate
                    old = at(source, t-Q(28)/rate,timings)
                    new = at(shifted,t,timings)
                    if ratio:
                        assert new*values[0] == old*anchor
                    else:
                        assert new-anchor == old-values[0]
                    count += 1

# Decimal endpoints can require one rounding step; genuine mismatches
# must not be treated as compatible, even when measurement units are small.
ends = 0
for baseline in range(1,31):
    for anchor in range(1,31):
        for end in range(1,31):
            target = Q(anchor*end,10*baseline)
            if Q(1,10) <= target <= 3:
                target = float(target)
                mapped = anchor/10 * ((end/10)/(baseline/10))
                assert abs(mapped-target) <= 8*ulp(target)
                assert abs(mapped-target-1e-7) > 8*ulp(target+1e-7)
                lhs,rhs = target*(baseline/10),(anchor/10)*(end/10)
                assert abs(lhs-rhs) <= 24*max(ulp(lhs),ulp(rhs))
                ends += 1
# Judge decimal opacity seam cancellation against a rational oracle. An
# adjacent but incompatible end value must not pass either layer witness.
alpha = 0
for first in range(21):
    for last in range(21):
        for start in range(21):
            end = start + last - first
            if 0 <= end <= 20:
                a,b,x,y = (float(Q(i,20)) for i in (first,last,start,end))
                unit = max(ulp(z) for z in (a,b,x,y))
                assert abs((x+(b-a))-y) <= 4*unit
                assert abs((y-x)-(b-a)) <= 6*unit
                wrong = y + (1e-9 if y < 0.5 else -1e-9)
                assert abs((x+(b-a))-wrong) > 4*unit
                assert abs((wrong-x)-(b-a)) > 6*unit
                alpha += 1
print("PASS",alpha,"decimal layer seams and incompatible controls")
print("PASS source gates,",count,"independent rational samples,",ends,"decimal seam cases; no Swift, provider or device execution")
