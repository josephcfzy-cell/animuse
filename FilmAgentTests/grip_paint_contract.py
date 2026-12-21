"""Independent vector-disclosure checks, no Swift, image generation or renderer."""
from itertools import product
from math import hypot
from pathlib import Path

root = Path(__file__).resolve().parents[1]
stage = (root / "Animuse/App/DirectorStage.swift").read_text(encoding="utf-8")
agent = (root / "Animuse/App/ProductionAgent.swift").read_text(encoding="utf-8")
body = stage.split("enum GripPaintState", 1)[1].split("static func handoffNotes(", 1)[0]
for token in [
    "winding != 0", "nearest > radius+Self.edgeSlack", "let opacity=pose.effectiveOpacity(layer)",
    "sampled.renderedArt(layer:layer,pose:pose)", "VectorArt.transformed(shape.commands,by:world)",
    "shape.gradient==nil", "if fill==0 && stroke==0 { continue }", "let stack = p.renderOrder",
    "pose.project.camera.multiplane?.enabled != true", "parent.isolatedGroup != true",
    "layer.maskStencils.isEmpty", "paintedProp.probe(grip,radius:1) == .solid",
    "if rank>a,isSleeve(layer)", 'layer.tags.contains("director:detail-of:近臂")',
    "cover.probe(grip,radius:2) == .solid", "paintedArm.probe(grip,radius:6) == .clear",
    "let grip=try take.expected(sample,pose:pose,clock:clock)", "var budget=4096",
    "return .indeterminate", "Data only; not a pixel measurement",
]:
    assert token in body, token
assert "rows.append(paint.visualCaption)" in stage and "+paint.caption" in stage
assert "Do not extrapolate to a frame number not included here" in agent
assert "let overlap=overlapEvidence?(i)" in agent and "try Task.checkCancellation()" in agent

def rectangle(x1,y1,x2,y2):
    return [(x1,y1),(x2,y1),(x2,y2),(x1,y2)]

def bounds(contour):
    return min(x for x,y in contour), min(y for x,y in contour), max(x for x,y in contour), max(y for x,y in contour)

# An independent ideal rectangle oracle: exact set interior/exterior and
# Euclidean boundary separation, with independently determined ring
# orientation. This is a diagnostic reference, not pixels from Animuse.
def box_facts(contour,q):
    x1,y1,x2,y2 = bounds(contour)
    dx = max(x1-q[0],0,q[0]-x2)
    dy = max(y1-q[1],0,q[1]-y2)
    if dx>0 or dy>0:
        return 0,hypot(dx,dy)
    pairs = list(zip(contour,contour[1:]+contour[:1]))
    twice = sum(a[0]*b[1]-b[0]*a[1] for a,b in pairs)
    return (1 if twice>0 else -1),min(q[0]-x1,x2-q[0],q[1]-y1,y2-q[1])

def analytic(shapes,q,r):
    any_material = False
    for alpha,rings in shapes:
        if alpha==0: continue
        rows=[box_facts(ring,q) for ring in rings]
        winding=sum(w for w,_ in rows)
        dist=min(d for _,d in rows)
        if winding!=0 and alpha==1 and dist>r+.30: return "solid"
        any_material |= winding!=0 or dist<=r+.30
    return "uncertain" if any_material else "clear"

def numeric(shapes,q,r):
    any_material = False
    for alpha,rings in shapes:
        if alpha==0: continue
        turns=0
        near=float("inf")
        for contour in rings:
            for a,b in zip(contour,contour[1:]+contour[:1]):
                ux,uy=b[0]-a[0],b[1]-a[1]
                vx,vy=q[0]-a[0],q[1]-a[1]
                t=max(0,min(1,(ux*vx+uy*vy)/(ux*ux+uy*uy)))
                near=min(near,hypot(vx-ux*t,vy-uy*t))
                if min(a[1],b[1])<=q[1]<max(a[1],b[1]):
                    on_ray = a[0]+(q[1]-a[1])*ux/uy
                    if q[0]<on_ray: turns += 1 if uy>0 else -1
        if turns and alpha>=.999 and near>r+.30: return "solid"
        any_material |= turns!=0 or near<=r+.30
    return "uncertain" if any_material else "clear"

shell=rectangle(-18,-25,18,25)
hole=rectangle(-9,-10,9,10)[::-1]
marker=rectangle(-2,-2,2,2)
cuff=rectangle(-5,-5,5,5)
prop=rectangle(-8,-9,8,9)
counter=0
for alpha,mode,orientation,r,x,y in product(
    [0,.5,1], [0,1,2], [True,False], [.5,1,2,6],
    [-19,-15,-9.5,-8,-7.5,-4,0,4,8,9.5,12,19],
    [-25.3,-10.3,-8,-4.5,0,3,5,9.1,10.3,14,25.3],
):
    rings=[shell] if mode==0 else [shell,hole if orientation else hole[::-1]]
    shapes=[(alpha,rings)]+([(0,[marker])] if mode==2 else [])
    assert analytic(shapes,(x,y),r)==numeric(shapes,(x,y),r)
    counter += 1

def state(arm,rawprop,arm_z,prop_z,above):
    p=(0,0)
    if analytic(rawprop,p,1)!="solid": return "indeterminate"
    actual_sleeve=[]; unknown=False
    for z,known,s in above:
        if z<=min(arm_z,prop_z): continue
        if s is None: return "indeterminate"
        if analytic(s,p,6)=="clear": continue
        if known and z>arm_z:
            if analytic(s,p,2)=="solid": actual_sleeve.append(z)
            else: unknown=True
        else: return "indeterminate"
    if actual_sleeve: return "sleeveCover"
    if unknown or (arm_z>prop_z and analytic(arm,p,1)!="clear"): return "indeterminate"
    if analytic(arm,p,.5)=="solid": return "paintedContact"
    return "openGap" if analytic(arm,p,6)=="clear" else "indeterminate"

open_arm=[(1,[shell,hole]),(0,[marker])]
solid_arm=[(1,[shell])]
object_ink=[(1,[prop])]
sleeve_ink=[(1,[cuff])]
assert state(open_arm,object_ink,10,100,[])=="openGap"
assert state(open_arm,object_ink,10,100,[(20,True,sleeve_ink)])=="sleeveCover"
assert state(open_arm,object_ink,10,100,[(120,True,sleeve_ink)])=="sleeveCover"
assert state(open_arm,object_ink,10,100,[(9,True,sleeve_ink)])=="openGap"
assert state(open_arm,object_ink,10,100,[(20,True,[(0,[cuff])])])=="openGap"
assert state(open_arm,object_ink,10,100,[(20,True,[(.5,[cuff])])])=="indeterminate"
assert state(open_arm,object_ink,10,100,[(20,False,sleeve_ink)])=="indeterminate"
assert state(open_arm,object_ink,10,100,[(20,True,None)])=="indeterminate"
assert state(open_arm,[(0,[prop])],10,100,[])=="indeterminate"
assert state(solid_arm,object_ink,10,100,[])=="paintedContact"
assert state(solid_arm,object_ink,100,10,[])=="indeterminate"

# Bound the deviation of adaptive chord approximations of varied cubic
# paths against dense de Casteljau sampling. Unresolved depth is never a
# negative coverage result. Compare an exact point-to-segment evaluator.
def midpoint(a,b):
    return ((a[0]+b[0])*.5,(a[1]+b[1])*.5)

def dist(p,a,b):
    ux,uy=b[0]-a[0],b[1]-a[1]
    vx,vy=p[0]-a[0],p[1]-a[1]
    q=ux*ux+uy*uy
    t=max(0,min(1,(ux*vx+uy*vy)/q)) if q else 0
    return hypot(vx-t*ux,vy-t*uy)

def adaptive(path,lo,hi,depth=0):
    a,b,c,d=path
    if max(dist(b,a,d),dist(c,a,d))<=.18: return [(lo,hi,a,d)]
    assert depth<9
    ab,bc,cd=midpoint(a,b),midpoint(b,c),midpoint(c,d)
    abc,bcd=midpoint(ab,bc),midpoint(bc,cd)
    center=midpoint(abc,bcd)
    mid=(lo+hi)*.5
    return adaptive((a,ab,abc,center),lo,mid,depth+1)+adaptive((center,bcd,cd,d),mid,hi,depth+1)

def cubic(path,t):
    u=1-t
    coef=[u**3,3*u*u*t,3*u*t*t,t**3]
    return tuple(sum(value*node[i] for value,node in zip(coef,path)) for i in range(2))

curves=0
for x,y,x2,y2 in product([-80,0,30],[-60,-4,0,5,60],[0,22,100],[-60,0,60]):
    path=((0,-5),(x,y),(x2,y2),(60,20))
    for lo,hi,a,b in adaptive(path,0,1):
        for i in range(1,8):
            assert dist(cubic(path,lo+(hi-lo)*i/8),a,b)<=.18+1e-8
            curves+=1

print(f"PASS independent vector/source reference: {counter} winding/alpha/edge samples, "
      f"{curves} bounded Bézier evaluations and 11 grip order/material cases. No Swift/device/render run.")
