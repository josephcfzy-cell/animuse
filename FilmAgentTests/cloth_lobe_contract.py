"""Reference geometry and source routing, NOT execution of Swift, Metal or iOS.

For straight edges in the original flattened 2D contours, compare the proposed
separating-axis gain with an independent event oracle. Changes in intersection
state occur at roots of the four endpoint orientation quadratics; collinear
overlap can also change when two endpoint coordinates coincide. Check the
event times and the open intervals between them (not just the end frame).
"""
import cmath
import itertools
import math
from pathlib import Path
import random

ROOT = Path(__file__).resolve().parents[1]
CORE = (ROOT / "Animuse/Core/VectorPointAnimation.swift").read_text()
BAKE = (ROOT / "Animuse/App/DirectorStage.swift").read_text()
FIXTURE = (ROOT / "NativeTests/DrawnVoiceFixture.swift").read_text()
for text, symbols in (
    (CORE, ("LiveCloth.evaluate(layer:layer,authored:keyed,pose:pose)", "func interLobeLimit(",
            "contains(a[0],in:b) || contains(b[0],in:a)", "bound(p+qa-qb,va[j]-vb[l])",
            "axis(da.perpendicular)", "axis(db.perpendicular)", "guard separated else { return nil }",
            "Sweep.runs(ring,next)", "if left.clear(of:right)", "for k in right.edges",
            "interLobeLimit(ring,deltas,sweeps,prior,velocities,priorSweeps,budget:&interLobeBudget)",
            "surfaceLimit(base,attempt")),
    (BAKE, ("LiveCloth.surfaceLimit(art,proposed,matrix:matrix,obstacles:obstacles)",)),
    (FIXTURE, ("testDrapeGuardsDiagonalAndConcavePaintIslandsButAllowsAuthoredOverlap",))
):
    for symbol in symbols:
        assert symbol in text, symbol


def dot(p, q):
    return (p.conjugate()*q).real


def cross(p, q):
    return (p.conjugate()*q).imag


def safe_gain(E, F):
    """Independent enumeration of endpoint inequalities on each fixed axis."""
    x, y, vx, vy = E
    u, v, vu, vv = F
    best = None
    for axis in (1, 1j, (y-x)*1j, (v-u)*1j, y-x, v-u):
        if abs(axis) < 1e-10:
            continue
        axis /= abs(axis)
        inequalities = [(dot(p-q, axis), dot(w-z, axis))
                        for p,w in ((x,vx),(y,vy)) for q,z in ((u,vu),(v,vv))]
        for sign in (1,-1):
            gap = min(sign*s for s,_ in inequalities)
            if gap <= 1e-8:
                continue
            reserve = min(1.5,gap/4)
            fraction = min([1.] + [(s*sign-reserve)/(-w*sign)
                                    for s,w in inequalities if sign*w < 0])
            best = fraction if best is None else max(best, fraction)
    return best


def edges(ring, vel):
    return [(ring[i-1], p, vel[i-1], vel[i]) for i,p in enumerate(ring)]


def inside(p, ring):
    # Signed winding via the accumulated argument instead of a ray count.
    if p in ring:
        return True
    turns = sum(cmath.phase((q-p)/(r-p)) for r,q,_,_ in edges(ring,[0]*len(ring)))
    return abs(turns) > math.pi


def lobe(a, va, b, vb):
    if inside(a[0], b) or inside(b[0], a):
        return 1
    caps = [safe_gain(e,f) for e,f in itertools.product(edges(a,va),edges(b,vb))]
    return 1 if None in caps else min(caps)


def intersect(E, F, t):
    a, b = E[0]+t*E[2], E[1]+t*E[3]
    c, d = F[0]+t*F[2], F[1]+t*F[3]
    turn = lambda x,y,z: cross(y-x,z-x)
    if (max(a.real,b.real)+1e-10 < min(c.real,d.real) or
        max(c.real,d.real)+1e-10 < min(a.real,b.real) or
        max(a.imag,b.imag)+1e-10 < min(c.imag,d.imag) or
        max(c.imag,d.imag)+1e-10 < min(a.imag,b.imag)):
        return False
    def side(z):
        return 1 if z > 1e-8 else -1 if z < -1e-8 else 0
    return (side(turn(a,b,c))*side(turn(a,b,d)) <= 0 and
            side(turn(c,d,a))*side(turn(c,d,b)) <= 0)


def roots(a,b,c):
    if abs(a) < 1e-12:
        return [] if abs(b) < 1e-12 else [-c/b]
    D = b*b-4*a*c
    if D < 0:
        return []
    sq = math.sqrt(D)
    return [(-b+sq)/(2*a),(-b-sq)/(2*a)]


def oracle(E,F,until):
    times = {0.,until}
    def add(t):
        if 0 < t < until:
            times.add(t)
    for x,y in ((E,F),(F,E)):
        p, v = x[1]-x[0], x[3]-x[2]
        for i in (0,1):
            q, w = y[i]-x[0], y[i+2]-x[2]
            for t in roots(cross(v,w),cross(p,w)+cross(v,q),cross(p,q)):
                add(t)
    for i,j in itertools.product((0,1), repeat=2):
        p, v = E[i]-F[j], E[i+2]-F[j+2]
        for h,k in ((p.real,v.real),(p.imag,v.imag)):
            if abs(k)>1e-10:
                add(-h/k)
    ts = sorted(times)
    return any(intersect(E,F,t) for t in ts+[(a+b)/2 for a,b in zip(ts,ts[1:])])


a = [0j,40+40j,40+44j,4j]
b = [z+12j for z in a]
gain = lobe(a,[0]*4,b,[-24j]*4)
assert 0.1 < gain < 8/24 and (8-24*gain)/math.sqrt(2) >= 1.41
assert math.isclose(gain,lobe(b,[-24j]*4,a,[0]*4))
assert math.isclose(gain,lobe(a,[19+21j]*4,b,[19-3j]*4))
assert lobe(a,[0]*4,b,[24j]*4) == lobe(a,[-24j]*4,b,[-24j]*4) == 1
u = [0,40,40+40j,32+40j,32+8j,8+8j,8+40j,40j]
tab = [14+18j,22+18j,22+25j,14+25j]
assert 0 < lobe(u,[0]*8,tab,[30]*4) < 10/30
outer = [-10-10j,50-10j,50+50j,-10+50j]
assert lobe(outer,[0]*4,tab,[80]*4) == 1
assert lobe(a,[0]*4,[z+4j for z in a],[-24j]*4) == 1
h = [-8-1j,8-1j,8+1j,-8+1j]
v = [-1-8j,1-8j,1+8j,-1+8j]
assert lobe(h,[0]*4,v,[-24j]*4) == 1

rng = random.Random(62026)
checked = clipped = tunnel = initially_touching = 0
for i in range(12_000):
    def vec():
        return complex(rng.randrange(-42,43),rng.randrange(-42,43))
    E,F = [tuple(vec() for _ in range(4)) for _ in range(2)]
    if i % 12 == 0:   # All endpoints collinear for the entire sweep.
        E,F = [tuple(z.real+0j for z in edge) for edge in (E,F)]
    if i % 17 == 0:   # Degenerate edges.
        F = F[0],F[0],F[2],F[3]
    cap = safe_gain(E,F)
    if intersect(E,F,0):
        assert cap is None, (E,F,cap)
        initially_touching += 1
        continue
    assert cap is not None and 0 < cap <= 1 and not oracle(E,F,cap), (E,F,cap)
    checked += 1
    clipped += cap < 1
    if not intersect(E,F,1) and oracle(E,F,1):
        assert cap < 1
        tunnel += 1
assert checked > 8000 and tunnel > 700 and clipped > tunnel
print(f"PASS reference, not native: {checked} disjoint moving edge pairs, {clipped} bounded; "
      f"{tunnel} collisions only between endpoints; {initially_touching} authored contacts.")
