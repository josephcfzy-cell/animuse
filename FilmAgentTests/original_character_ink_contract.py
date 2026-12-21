#!/usr/bin/env python3
"""Independent flat-vector reference for Animuse's opt-in character art gate.
This is source/numeric validation, not a Swift run, raster renderer or API use.
"""
from collections import Counter, deque
from itertools import product
from pathlib import Path

repo = Path(__file__).resolve().parents[1]
art = (repo / "Animuse/App/DirectorArt.swift").read_text()
app = (repo / "Animuse/App/AppModel+FilmAgent.swift").read_text()
quality = art.split("struct OriginalArtQuality", 1)[1].split("/// Advisory on the final attempt", 1)[0]
for item in (
    "let headSamples:Int", "let bodySamples:Int", "let articulatedSites:Int",
    "DirectorPartLayout.dressed(parts,rear:angle == .back)", "let front=painter.last(where:{ $0.contains(p) })",
    "front.owner==part.joint", "TonalField(shape)", "abs(21*dr+72*dg+7*db)>=1_300",
    "maxSilhouette*100 >= seen*72", "minimum=max(14,(seen*8+99)/100)",
    "borders.values.contains(where:{ $0>=4 })", 'anchored(["头"],near:head.pivot,radius:12,also:"躯干")',
    "[0.25,0.5,0.75].allSatisfy", "Task.checkCancellation()", "LiveCloth.polygon(shape)",
    "contains(p,includeEdge:false)", "return includeEdge",
):
    assert item in quality, item
fresh = app.split('phase = "绘制角色 ', 1)[1].split("if case .drawing(let parts) = sources[i]", 1)[0]
assert fresh.count("try DirectorDrawing.requireOriginalArtQuality(parts)") == 2
assert fresh.count("if board.originalLook != nil") == 2
assert "client.ask(DirectorDrawing.Speaking.self" in fresh and "client.ask(DirectorDrawing.self" in fresh
assert "system:specification + refined" in fresh
reuse = app.split("} else if let reused {",1)[1].split('phase = "绘制角色 ',1)[0]
assert "requireOriginalArtQuality" not in reuse

S=24
a=(136,132,164)
b=(83,91,127)
same=(141,137,169)
black=(22,26,50)
neon=(20,240,30)


def dist(p,q):
    return sum((x-y)**2 for x,y in zip(p,q))


def fill_at(shape,x,y):
    """Check coverage of independent axis-aligned fixture polygons."""
    x0,y0,x1,y1,material=shape
    if not (x0<=x<=x1 and y0<=y<=y1):
        return False,None
    if callable(material):
        return True,material((x-x0)/(x1-x0),(y-y0)/(y1-y0))
    return True,material


def sample(stack,x,y,owner):
    for who,shape in reversed(stack):
        hit,pigment=fill_at(shape,x,y)
        if hit:
            return pigment if who==owner else None
    return None


def neighbours(i):
    return [j for j in (i-S,i+S) if 0<=j<S*S]+[i+d for d in (-1,1) if 0<=(i%S)+d<S]


def independent(grid, region):
    seen = len(region)
    if seen<96:
        return False
    def flood(available, cross):
        left=set(available)
        labels={}
        groups=[]
        while left:
            start=left.pop()
            q=deque([start])
            labels[start]=len(groups)
            size=0
            while q:
                j=q.popleft()
                size+=1
                for n in neighbours(j):
                    if n in left and (cross or grid[n]==grid[start]):
                        left.remove(n)
                        q.append(n)
                        labels[n]=len(groups)
            groups.append((size,grid[start]))
        return groups,labels
    connected,_=flood(region,True)
    if max(s for s,_ in connected)*100 < 72*seen:
        return False
    groups,labels=flood(region,False)
    threshold=max(14,(8*seen+99)//100)
    borders=Counter()
    for i in region:
        for j in neighbours(i):
            if j<=i or j not in labels or labels[i]==labels[j]:
                continue
            g,h=labels[i],labels[j]
            c,d=groups[g],groups[h]
            dr,dg,db=[u-v for u,v in zip(c[1],d[1])]
            if min(c[0],d[0])>=threshold and abs(21*dr+72*dg+7*db)>=1300 and max(dr,dg,db)-min(dr,dg,db)<=70:
                borders[tuple(sorted((g,h)))]+=1
    return max(borders.values(),default=0)>=4


def scene(left,right,gradient=False,cover=None,w=120,h=144):
    # Front draws over author-authored pigment rather than changing its source.
    edge=left*w
    field=(lambda u,v: a if u<left else b) if gradient else a
    stack=[("head",(0,0,w,h,field))]
    if not gradient:
        stack.append(("head",(edge,right*h,w,h,b)))
    if cover is not None:
        stack.append(cover(w,h))
    grid=[sample(stack,w*(x+.5)/S,h*(y+.5)/S,"head") for y in range(S) for x in range(S)]
    return independent(grid, {i for i,e in enumerate(grid) if e is not None})


cases=0
for left,height,orient,fmt in product((.20,.4,.5,.63,.78),(.0,.1,.2,.36), ((60,180),(180,60),(88,135)),(False,True)):
    w,h=orient
    assert scene(left,height,gradient=fmt,w=w,h=h)
    # Foreground unmeasurable paint or wrong-owner layer must not count the
    # hidden shadow. To the same model this has identical first two fills.
    assert not scene(left,height,gradient=fmt,w=w,h=h,cover=lambda w,h:("hair-other",(0,0,w,h,None)))
    assert not scene(left,height,gradient=fmt,w=w,h=h,cover=lambda w,h:("head",(left*w,0,w,h,a)))
    cases+=3

# Only one of the following has a broad neighboring pigment; hundreds
# of same-tone or spatially isolated micro marks cannot substitute for it.
for other,match in ((b,True),(same,False),(a,False),(black,True),(neon,False)):
    stack=[("torso",(0,0,100,120,a)),("torso",(40,0,100,120,other))]
    grid=[sample(stack,100*(x+.5)/S,120*(y+.5)/S,"torso") for y,x in product(range(S),repeat=2)]
    assert independent(grid,set(range(S*S)))==match
    cases+=1

for ox,oy in product(range(3),repeat=2):
    split=[None]*(S*S)
    for x,y in product(range(S),repeat=2):
        i=y*S+x
        if (x+ox)%4==0 and (y+oy)%4==0:
            split[i]=b
        elif x<7 or x>16:
            split[i]=a
    assert not independent(split,{i for i,t in enumerate(split) if t})
    cases+=1

def anchored(p,painted,r=8):
    return sum(painted(p[0]+x*r/2,p[1]+y*r/2) for x,y in product(range(-2,3),repeat=2))>=3

continuity=0
for x0, gapY,r in product(range(-30,31,5), (25,45,75), (7,8,9)):
    # Each limb landmark qualifies on its own. The gap is in an interior
    # connection between registered joints, where the validator also samples.
    def safe(x,y):
        return x0-r<=x<=x0+r and 0<=y<=145
    def damaged(x,y):
        return safe(x,y) and not (gapY-13<y<gapY+13)
    sites=[(x0,0),(x0,100),(x0,125),(x0,145)]
    assert all(anchored(p,safe) and anchored(p,damaged) for p in sites)
    between=[(x0,y) for y in (25,50,75)]
    assert all(anchored(p,safe,5) for p in between)
    assert not all(anchored(p,damaged,5) for p in between)
    continuity+=len(sites)+len(between)
for delta in range(-25,26):
    def neck(x,y):
        return -20<=x<=20 and -32<=y<=12 and -12<=x-delta<=12 and 0<=y<=44
    if abs(delta)<20:
        assert anchored((0,0),neck,12)
    continuity+=1

# A head and torso may share a line without any actual painted overlap.
assert not anchored((0,0), lambda x,y: -20<x<20 and -40<y<0 and 0<y<50, 12)
continuity+=1
print(f"original character source/geometry: {cases} visible-tonal and silhouette cases; {continuity} anchored/interval probes")

# In the native model a pressure stop is indexed on the original command.
# Check the call chain separately from the independent geometry below.
service=(repo/"Animuse/App/ProductionAgent.swift").read_text()
for token in (
    "try requireOpenHand(part)", "try connectedLimb(from:part.pivot",
    "try connectedLimb(from:chain.hinge", "part.withFingers(digits).fingers==digits",
    "surface.contains(p,includeEdge:false)", "side(other.base,digit)*side(other.tip,digit)",
    "clear.count>=2", "guard folds==steps || rims==steps", "back.slot<surface.slot",
    "narrowStart:firstWidth<lastWidth", "min(firstWidth,lastWidth)*1.25",
    "pen.hiddenEdges=(1...last).filter", "if !leg { art.shapes[s].strokeHex=color }",
    "art.shapes[s].ink=plan.pen", "next.fingers==part.fingers",
    "try art.validateInk()", "if protectContact", "part.profileEye.map",
):
    assert token in quality,token
assert fresh.count("requireHandDeclarations(drawing.pieces,in:parts)")==2
for route in ("in:result","in:parts","in:repaired","in:art.parts"):
    assert "requireHandDeclarations(drawing.pieces,"+route+")" in service
worker=app.split("private actor FilmAgentWorker {",1)[1].split("func episodeMovieDigest",1)[0]
assert worker.index("guard portrait else")<worker.index("finishPortrait(")<worker.index("finishLinework(")
assert "protectContact:contact" in app and "folds += plate.folds" in app

# Straight and bent limb corridors, disconnected islands, and a one-row
# jump between two strips. Reachability is via a breadth-first walk along
# the long axis, never through a sleeve or directly from one end to another.
def through(points,n):
    q=deque((x,1) for x in range(-3,4) if (x,1) in points)
    reached=set(q)
    while q:
        x,y=q.popleft()
        if y==n-1:
            return True
        for xx in range(x-1,x+2):
            p=(xx,y+1)
            if p in points and p not in reached:
                q.append(p)
                reached.add(p)
    return False

corridors=0
for n in range(12,101):
    curve={(x,y) for y in range(1,n) for x in range(-3,4) if abs(x-min(y,n-y,3))<=1}
    assert through(curve,n)
    assert not through({(-2 if y<n//2 else 2,y) for y in range(1,n)},n)
    gap=next(y for y in range(2,n-1) if y not in {n//4,n//2,3*n//4})
    assert not through({(x,y) for x,y in curve if y!=gap},n)
    corridors+=3

# Permute four finger endpoints without changing the index-to-little base
# order. Only one of the 24 fans is free of proper crossings, in either hand.
from itertools import permutations
def cross(p,q,r):
    return (q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0])
def crosses(a,b,c,d):
    return cross(a,b,c)*cross(a,b,d)<0 and cross(c,d,a)*cross(c,d,b)<0
fans=0
for flip,tilt,fan in product((-1,1),range(-4,5),permutations(range(4))):
    bones=[((flip*i*6,0),(flip*(j*7+tilt),17)) for i,j in enumerate(fan)]
    clash=any(crosses(*bone,*other) for i,bone in enumerate(bones) for other in bones[:i])
    assert clash==(fan!=(0,1,2,3))
    fans+=1

# Independent edge tests with a rectangular cover and actual triangular
# cross-sections. Reversing winding must not reverse the physical taper.
def exposed(point):
    x,y=point
    return not (100<=x<=126 and -290<=y<=-200)
corners=[(104,-281),(143,-281),(143,-210),(104,-210)]
def entire(a,b):
    return all(exposed((a[0]+(b[0]-a[0])*i/100,a[1]+(b[1]-a[1])*i/100)) for i in range(101))
assert [entire(a,b) for a,b in zip(corners,corners[1:]+corners[:1])]==[False,True,False,False]
tapers=0
for length,width,reverse in product(range(20,121,2),range(3,8),(False,True)):
    tip=(0,length)
    root=(-width/2,0)
    a,b=(tip,root) if reverse else (root,tip)
    def across(t):
        y=(1-t)*a[1]+t*b[1]
        return width*(1-y/length)
    narrow=a if across(.1)<across(.9) else b
    assert narrow==tip
    tapers+=1
print(f"PASS body ink reference: {corridors} limb corridors, {fans} finger fans, {tapers} fold directions and partial occlusion")

# Local light is baked in stage space, then sampled through the actor and
# part transforms. Check against a separate sequential inverse on both axes.
from math import cos, sin, radians, dist
stage=(repo / "Animuse/App/DirectorStage.swift").read_text()
lighting=stage.split("private static func projectLight(",1)[1].split("struct FootShadowSample",1)[0]
for item in ("offset.length<=64", "frame==cut.upperBound-1 ? .segmentStep",
             "caster.order>receiver.order", "caster.boundBoneIDs==receiver.boundBoneIDs",
             "MaskStencil(source:receiver.id,excludeStrokes:true)", "guard ray != .zero",
             "MaskStencil(source:matte.id,operation:.subtract)", "sample.curveWindow=key.curveWindow",
             "try ProjectFile.validate(candidate)", "director:look-ground"):
    assert item in lighting,item
assert "active.count==1,let pair=active.first,pair.allSatisfy" in stage
assert "director:look-layers:" in app

def rotate(v,degrees):
    x,y=v
    a=radians(degrees)
    return x*cos(a)-y*sin(a),x*sin(a)+y*cos(a)

def forward(v,angle,sx,sy):
    return rotate((v[0]*sx,v[1]*sy),angle)

def inverse(v,angle,sx,sy):
    x,y=rotate(v,-angle)
    return x/sx,y/sy

poses=0
for side,pan,nod,zoom,ray in product((-1,1),range(-75,76,15),range(-45,46,5),(.5,1,1.8),
                                      ((.65,.76),(-.65,.76),(0,1))):
    body=(pan,side*zoom,zoom*.82)
    head=(nod,1.05,.9)
    def world(v):
        return forward(forward(v,*head),*body)
    a,c=world((1,0))
    b,d=world((0,1))
    det=a*d-b*c
    u,v=ray
    local=((d*u-b*v)/det,(a*v-c*u)/det)
    assert dist(local,inverse(inverse(ray,*body),*head))<1e-10
    assert dist(world(local),ray)<1e-10
    poses+=1

# A swinging lock translated to the right: remove self-coverage and clip
# at the cheek. A shadow frozen at the initial pose fails both later samples.
face=set(range(0,20))
for tip,expected in [(7,{8,9,10}),(18,{19}),(21,set())]:
    lock=set(range(tip-5,tip+1))
    shifted={x+3 for x in lock}
    assert (shifted & face)-lock==expected
print(f"PASS local light reference: {poses} reflected/rotated poses and three animated matte samples")

assert "let seam=(samples[prior].time+sample.time)*0.5" in stage
assert "if let switchTime { write(switchTime,.segmentStep) }" in stage
checked=0
for frame in range(1,1440):
    before,after=(frame-1)/24,frame/24
    switch=(before+after)/2
    for centre,plate in [(before,"old"),(after,"new")]:
        for offset in (-.25,-.125,0,.125,.25):
            sampled="old" if centre+offset/24<switch else "new"
            assert sampled==plate
            checked+=1
print(f"PASS contact-shadow switch reference: {checked} shutter samples around angle cuts")
