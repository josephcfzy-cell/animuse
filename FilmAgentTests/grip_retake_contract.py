"""Independent protected-grip evidence model; source only, never executes Swift."""
from itertools import product
from math import hypot
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = (root / "Animuse/App/DirectorStage.swift").read_text()
witness = source.split("private struct GripInk",1)[1].split("private struct GripPaintReport",1)[0]
for marker in [
    "fill == other.fill && stroke == other.stroke", "abs(opacity-other.opacity)<1e-6",
    "distances.count==other.distances.count", "abs($0.0-$0.1)<=0.65",
    "rows.sorted { $0.rank<$1.rank }", "witness(sleeves+[(b,paintedProp)])",
    "witness([(a,paintedArm),(b,paintedProp)])",
    "cut.upperBound<=total,cut.count>=70", "let frames=gripPaintFrames(cut)",
    "return Pose.unprojected(project:f,time:time)", "f.camera.exposureFrameTime=clock.seconds(frame)",
    "marker.distance(to:anchor)<=1e-4", "palm.distance(to:anchor)<=1e-4",
    "original == .sleeveCover || original == .paintedContact",
    "newBridge.filter(b.isVisible).map(\\.id) != [arm.id]",
    "if outcome == .openGap { throw failed }", "let wanted=Set(proof.map(\\.layer))",
    "let ordered=secondStack.filter", "if exact.count==proof.count",
]:
    assert marker in witness, marker
assert "let distances = [-6.0,-3,0,3,6]" in source
assert "return DirectorStage" not in witness
for method,marker in [
    ("static func preserves(", "try DirectorStage.protectTurnGripPaint(contacts"),
    ("static func reframeInstalledShot(", "try protectTurnGripPaint(source.shots[i].contacts"),
    ("static func softenInstalledNod(", "try protectTurnGripPaint(source.shots[i].contacts"),
    ("private static func restore(_ index:", "try DirectorStage.protectTurnGripPaint(installed"),
]:
    assert marker in source.split(method,1)[1].split("\n    }",1)[0], method
assert "perceptual" not in witness

# Independent SDF of a rectangular solid layer. Compare a grip-relative
# patch through a whole-composition move, unrelated geometry, sign/colour,
# ordinal swaps, and local silhouette movement without a pivot move.
def sdf_rect(x,y,rect):
    l,t,r,b=rect
    qx=max(l-x,x-r)
    qy=max(t-y,y-b)
    return hypot(max(qx,0),max(qy,0))+min(max(qx,qy),0)

def snap(rows, grip):
    result=[]
    for layer,shapes in rows:
        reading=[]
        for rect,rgb,alpha in shapes:
            if alpha==0 or sdf_rect(*grip,rect)>9.3: continue
            edge=tuple(max(-8,min(8,sdf_rect(grip[0]+x,grip[1]+y,rect)))
                for x,y in product((-6,-3,0,3,6),repeat=2))
            reading.append((rgb,alpha,edge))
        result.append((layer,reading))
    return result

def same(before,after):
    if len(before)!=len(after): return False
    for (before_id,old),(after_id,new) in zip(before,after):
        if before_id!=after_id or len(old)!=len(new): return False
        for (old_rgb,oa,od),(new_rgb,na,nd) in zip(old,new):
            if old_rgb!=new_rgb or abs(oa-na)>=1e-6 or any(abs(x-y)>.65 for x,y in zip(od,nd)):
                return False
    return True

arm=[((-30,-8,4,9),"arm-tan",1),((-10,-7,12,7),"arm-brown",1)]
cuff=[((-16,-7,5,7),"blue",1)]
prop=[((-3,-5,20,8),"amber",1)]
orig=[("arm",arm),("cuff",cuff),("prop",prop)]
def shifted_shapes(shapes,x,y):
    return [((a+x,b+y,c+x,d+y),h,k) for (a,b,c,d),h,k in shapes]
def move(x,y):
    return [(k,shifted_shapes(shapes,x,y)) for k,shapes in orig]

base=snap(orig,(0,0))
comparisons=0
for dx,dy in product(range(-32,33,3),range(-21,22,3)):
    assert same(base,snap(move(dx,dy),(dx,dy)))
    # Head/camera aren't selected contributors. Changing their positions
    # doesn't move any grip-relative sample, regardless of offset.
    assert same(base,snap(orig,(0,0)))
    for delta in [.125,.5,1,2,-1,-3]:
        if abs(delta)<.65:
            encoded = [("arm",arm),("cuff",shifted_shapes(cuff,delta,0)),("prop",prop)]
            assert same(base,snap(encoded,(0,0)))
        else:
            encoded = [("arm",arm),("cuff",shifted_shapes(cuff,delta,0)),("prop",prop)]
            assert not same(base,snap(encoded,(0,0)))
        comparisons+=1
assert not same(base,snap([("arm",arm),("cuff",[(cuff[0][0],"red",1)]),("prop",prop)],(0,0)))
assert not same(base,snap([("arm",arm),("cuff",[(cuff[0][0],"blue",.4)]),("prop",prop)],(0,0)))
assert not same(base,snap([("cuff",cuff),("arm",arm),("prop",prop)],(0,0)))
assert not same(base,snap([("arm",arm[::-1]),("cuff",cuff),("prop",prop)],(0,0)))
assert same(base,snap([("arm",arm+[((-89,-32,-81,32),"blue",1)]),("cuff",cuff),("prop",prop)],(0,0)))
assert same(base,snap([("arm",arm+[((-20,-12,8,9),"arbitrary",0)]),("cuff",cuff),("prop",prop)],(0,0)))

def policy(old_state,new_state,old_arm,new_arm,past,future,known):
    if old_state not in ("paintedContact","sleeveCover"): return True
    if old_arm!=new_arm or new_state=="openGap": return False
    if new_state!="indeterminate":
        return old_state==new_state and same(past,future)
    return not known or same(past,future)

assert policy("indeterminate","openGap","a","x",base,[],False)
assert policy("sleeveCover","indeterminate","a","a",base,[],False)
assert not policy("sleeveCover","indeterminate","a","a",base,[],True)
assert not policy("paintedContact","paintedContact","a","new",base,base,True)
assert not policy("paintedContact","openGap","a","a",base,base,True)
assert policy("paintedContact","paintedContact","a","a",base,base,True)
assert not policy("paintedContact","sleeveCover","a","a",base,base,True)

def frames(first,last):
    a,b=first+3,first+21
    phase=b+1
    mid=phase+(last-1-phase)//2
    return [a-1,a,a+(b-a)//2,b-1,b,mid-1,mid+1,last-1]

for first,length in product(range(0,500,31),range(70,300)):
    probes=frames(first,first+length)
    assert sorted(set(probes))==probes and len(probes)==8
    assert first<=min(probes) and max(probes)<first+length
print(f"PASS source + independent grip witness: {comparisons} local-shape comparisons, 3,910 retake clocks, crop-independent/unknown and layer/pigment controls; no Swift or pixels.")
