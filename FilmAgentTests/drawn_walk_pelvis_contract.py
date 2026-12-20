"""Independent drawn-boot/clock oracle. No Swift, API or renderer invocation."""
from math import acos, atan2, ceil, cos, floor, hypot, pi, sin, sqrt
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
swift = (root / "Animuse/App/DirectorStage.swift").read_text(encoding="utf-8")
fixture = (root / "NativeTests/DrawnVoiceFixture.swift").read_text(encoding="utf-8")
walk = swift.split("private enum DrawnWalkAttempt", 1)[1].split("private static let turnLegNames", 1)[0]
for token in ["original == .inkTooLow,continuous != nil", "stride:stride,pelvisPreference:4",
              "let chosen = max(lo,min(hi,preferred))", "sy*(chosen-nominal)",
              "abs(extra-prior.value) > 96*", "m.apply(pose.boneTail(leg.foot)).distance(to:marks[i][j])<1e-5",
              "m.apply(pose.boneHead(leg.foot)).distance(to:marks[i][j]-scaled(leg.toe-leg.ankle))<1e-5",
              "root.apply(base.pivot).x-x", "candidate.layers[rig.shadow].anim.x.value",
              "bounds.maxY > startY+leg.toe.y+10", "guard !inkTooLow else { return .inkTooLow }",
              "p = candidate"]:
    assert token in walk, token
assert walk.index("guard !inkTooLow else { return .inkTooLow }") < walk.index("p = candidate")
foley = swift.split("enum FilmFootstepFoley", 1)[1]
for token in ["case .articulated(let views)", "abs(points[0].y-points[1].y) <= epsilon",
              "abs(pose.restTail(foot).y) <= epsilon", "art.bounds == VectorArt.computeBounds(art.shapes)",
              "abs(art.bounds.maxY-pad) <= epsilon", "abs(nominal-points[0].y-pad) <= epsilon",
              "if f == first { ground = try feet.registeredGround", "abs(points.map(\\.y).max()!-ground) <= epsilon"]:
    assert token in foley, token

def sub(a,b): return (a[0]-b[0], a[1]-b[1])
def add(a,b): return (a[0]+b[0], a[1]+b[1])
def dot(a,b): return a[0]*b[0]+a[1]*b[1]
def mul(a,x): return (a[0]*x,a[1]*x)
def length(a): return hypot(*a)
def unit(a): return mul(a,1/length(a))
def direction(a): return atan2(a[1],a[0])
def polar(a): return (cos(a),sin(a))
def rot(v,a): return (v[0]*cos(a)-v[1]*sin(a),v[0]*sin(a)+v[1]*cos(a))
def ease(u):
    t = min(1,max(0,u))
    return t*t*(3-2*t)
def clamp(v,lo,hi): return max(lo,min(hi,v))

# Reconstruct legacy grid/barycentric paint weights for the exact boots
# and explicit limb additions in the native walking+turn regression.
# SVGParser's implicit width=1 produces a 1.5px (inert) VectorArt pad.
PAD = 1.5
def leg(name,h,k,a,t):
    raw = re.search(r'let '+name+r'Leg = piece.*?\[(.*?)\]\)',fixture,re.S)[1]
    points = []
    for path in re.findall(r'"([^"]+)"',raw):
        values = [int(i) for i in re.findall(r'-?\d+',path.split(" ",1)[1])]
        points += list(zip(values[::2],values[1::2]))
    lo = tuple(min(p[i] for p in points)-PAD for i in range(2))
    hi = tuple(max(p[i] for p in points)+PAD for i in range(2))
    size = sub(hi,lo)
    cols,rows = [max(1,floor(x/20+.5)) for x in size]
    l1,l2 = length(sub(k,h)),length(sub(a,k))
    axis1 = unit(add(unit(sub(k,h)),unit(sub(a,k))))
    axis2 = unit(add(unit(sub(a,k)),unit(sub(t,a))))
    r1 = max(4,min(l1,l2)*.25)
    r2 = max(2,min(l2,length(sub(t,a)))*.25)
    def vertex(x,y):
        p = add(lo,(size[0]*x/cols,size[1]*y/rows))
        low = ease(.5+dot(sub(p,k),axis1)/(2*r1))
        end = ease(.5+dot(sub(p,a),axis2)/(2*r2))
        return (1-low,low*(1-end),low*end)
    def mesh(p):
        x,y = ((p[0]-lo[0])/size[0]*cols,(p[1]-lo[1])/size[1]*rows)
        i,j = floor(x),floor(y)
        u,v = x-i,y-j
        triangle = [(i,j,1-u-v),(i+1,j,u),(i,j+1,v)] if u+v<=1 else [(i+1,j,1-v),(i,j+1,1-u),(i+1,j+1,u+v-1)]
        coefficients = [(vertex(x,y),w) for x,y,w in triangle]
        return tuple(sum(a[k]*w for a,w in coefficients) for k in range(3))
    rest1,rest2 = direction(sub(k,h)),direction(sub(a,k))
    bend = -1 if rest2>rest1 else 1
    return h,k,a,t,l1,l2,rest1,rest2,bend,[(p,mesh(p)) for p in points]

legs = [leg("near",(-25,-165),(-12,-90),(-26,-18),(-4,0)),
        leg("far",(25,-171),(38,-91),(36,-17),(66,0))]
distance = 13*19.2
N = ceil(distance/68)
limit = min(item[4]+item[5] for item in legs)*.25
assert N == 4

def reach(h,ankle,a,b):
    dx = abs(ankle[0]-h[0])
    gap = ankle[1]-h[1]
    outer,inner = a+b-1e-5,abs(a-b)+1e-5
    assert dx<outer
    return gap-sqrt(outer**2-dx**2),gap-max(1e-5,sqrt(max(0,inner**2-dx**2)))

def sample(q,requested):
    s = min(N-1,int(N*q))
    u = N*q-s
    lift = sin(pi*u)**2
    body = -5*lift
    def anchor(j):
        if j<=0: return 0
        return distance if j>=N-1 else (j+.5)*distance/N
    toes = []
    for j in range(2):
        planted = (j==0)==(s%2==0)
        x = anchor(s) if planted else anchor(s-1)+(anchor(s+1)-anchor(s-1))*ease(u)
        toes.append((x,-25*lift if not planted else 0))
    assert max(p[1] for p in toes) == 0
    offsets = [(x-q*distance,y) for x,y in toes]
    support = [reach(h,add(a,(offset[0],offset[1]-body)),l1,l2)
               for (h,k,a,t,l1,l2,*_),offset in zip(legs,offsets)]
    lo = max(-limit,*(v[0] for v in support))
    hi = min(limit,*(v[1] for v in support))
    assert lo <= hi
    preferred = requested*sin(pi*q)**2 if 0 < q < 1 else 0
    chosen = clamp(preferred,lo,hi) if 0 < q < 1 else 0
    neutral = clamp(0,lo,hi) if 0 < q < 1 else 0
    extra = chosen-neutral
    assert 0 <= extra <= requested+1e-9
    if q in [0,1]: assert extra == 0
    y = body+chosen
    bottoms,markers = [],[]
    for (h,k,a,t,l1,l2,rest1,rest2,bend,points),offset in zip(legs,offsets):
        ankle = add(a,(offset[0],offset[1]-y))
        un = sub(ankle,h)
        d = length(un)
        if q in [0,1]:
            f,g = rest1,rest2
        else:
            # Solve by triangle projection, not the production relative-angle formula.
            x = (l1*l1+d*d-l2*l2)/(2*d)
            z = sqrt(max(0,l1*l1-x*x))
            ux,uy = unit(un)
            K = add(h,(ux*x-uy*z*bend,uy*x+ux*z*bend))
            f,g = direction(sub(K,h)),direction(sub(ankle,K))
        K = add(h,mul(polar(f),l1))
        A = add(K,mul(polar(g),l2))
        assert length(sub(ankle,A)) < 1e-8
        markers.append(add(add(A,sub(t,a)),(q*distance,y)))
        inks = []
        for point,(wa,wb,wc) in points:
            upper = add(h,rot(sub(point,h),f-rest1))
            lower = add(K,rot(sub(point,k),g-rest2))
            planted = add(A,sub(point,a))
            inks.append(y+PAD+wa*upper[1]+wb*lower[1]+wc*planted[1])
        bottoms.append(max(inks))
    return max(bottoms),extra,markers

# Two joining cut segments at the exact shot widths and station distances.
# Monotone cubic root passes F72 with nonzero speed; no snap at insertion.
frames = [0,72,143]
travel = [0,6*19.2,distance]
p0,p1 = (travel[1]-travel[0])/72,(travel[2]-travel[1])/71
w0,w1 = 2*71+72,71+2*72
tangents = [0,(w0+w1)/(w0/p0+w1/p1),0]
def progress(frame):
    lane = int(frame>=72)
    span = frames[lane+1]-frames[lane]
    u = (frame-frames[lane])/span
    # Hermite basis split by the four endpoints/slopes, unlike Run.pose.
    part = (2*u**3-3*u*u+1)*travel[lane]+(-2*u**3+3*u*u)*travel[lane+1]
    part += (u**3-2*u*u+u)*span*tangents[lane]+(u**3-u*u)*span*tangents[lane+1]
    return clamp(part/distance,0,1)

rays = [acos(1-2*(i+.5)/4)/pi*.5-.25 for i in range(4)]
times = {float(i) for i in range(144)}|{i+.5 for i in range(143)}
for i in range(144):
    # Protect outgoing/incoming renderer cuts, cap at last authored pose.
    lo,hi = (0,72) if i<72 else (72,143)
    times.update(clamp(i+r,lo,hi) for r in rays)
original_max, corrected_max, ankle_error, speed = 0.,0.,0.,0.
prior = None
for frame in sorted(times):
    q = progress(frame)
    old,_,before = sample(q,0)
    new,extra,after = sample(q,4)
    original_max,corrected_max = max(original_max,old),max(corrected_max,new)
    ankle_error = max(ankle_error,*(length(sub(a,b)) for a,b in zip(before,after)))
    if prior is not None:
        speed = max(speed,abs(extra-prior[1])*24/(frame-prior[0]))
    prior = frame,extra

assert original_max > 12,original_max
assert corrected_max < 10,corrected_max
assert ankle_error < 1e-8 and speed < 96,(ankle_error,speed)
assert sample(0,4)[1] == sample(1,4)[1] == 0

# Source neutral calibration uses the existing strict physics floor, not
# any offset up to a tolerance: only exact padding can explain it.
def register(nominal,y1,y2,pad):
    eps=1e-6
    if abs(max(y1,y2)-nominal)<=eps:
        return nominal
    if abs(y1-y2)>eps or abs(nominal-y1-pad)>eps:
        return None
    return y1
assert register(869,867.5,867.5,1.5) == 867.5
assert register(869,868.0,868.0,1) == 868.0
assert register(869,869,869,1.5) == 869
assert register(869,867.75,867.75,1.5) is None
assert register(869,867.50,867.25,1.5) is None
assert register(869,866.0,866.0,1.5) is None

print(f"PASS independent native geometry reference + source: {len(times)} times; "
      f"original boot bound {original_max:.3f}px → {corrected_max:.3f}px vs fixed 10px; "
      f"unchanged IK anchors to {ankle_error:.2e}px; additional Y speed {speed:.3f}px/s. No Swift/Apple run.")
