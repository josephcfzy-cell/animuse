#!/usr/bin/env python3
"""Black-box test of three outgoing modes via the production HTML player.
Compare actual decoded pixels to formulas independent of the Swift sampler.
Optionally test the two controller outputs in place of the standalone fixture.
"""
from pathlib import Path
import sys
import math
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1] / "Examples/Cinema"))
import render

root = Path(sys.argv[1])
colors = [(90,232,188),(255,195,93),(242,79,95)]
mask = (1<<64)-1

def tap(seed):
    # Independent xorshift64* reference for the seeded lattice.
    s = (seed*0x9E3779B97F4A7C15 & mask) | 1
    s ^= s>>12
    s ^= (s<<25)&mask
    s ^= s>>27
    return ((s*0x2545F4914F6CDD1D & mask)>>11)/2**52-1

def smoother(x):
    v = max(0,min(1,x))
    return v**5+5*v**4*(1-v)+10*v**3*(1-v)**2

def point(i,t):
    knot = [[0,24,112,128],[0,96,48,144],[0,56,56,152]][i]
    times = [0,1,2,3.75 if i==1 else 3]
    if i==1 and 2 <= t < 3.75:
        t = 0.25+(t-2)%1
    base = np.interp(t,times,knot)
    if not 1 <= t < 2:
        return base
    u = t-1
    if i == 0:
        # Evaluate cubic as four Bernstein control points, not Hermite basis.
        c1 = 24+(2*24*88/(24+88))/3
        c2 = 112-(2*88*16/(88+16))/3
        return 24*(1-u)**3+3*c1*u*(1-u)**2+3*c2*u*u*(1-u)+112*u**3
    if i == 2:
        cell = math.floor(4*u)
        fraction = smoother(4*u-cell)
        field = tap(73+cell)*(1-fraction) + tap(74+cell)*fraction
        return 56+26*field*smoother(4*u)*smoother(4*(1-u))
    return base

def read(name):
    src = root/(name+".html")
    _,svg,config = render.extract(src)
    assert (config["w"],config["h"],config["n"]) == (240,120,97)
    return dict(render.frames(src,svg,240,120,1,list(range(96))))

def verify(data):
    assert set(data) == set(range(96))
    worst = 0
    for frame,raw in data.items():
        image = np.frombuffer(raw,np.uint8).reshape(120,240,4)
        for i,match in enumerate(colors):
            ys,xs = np.nonzero(np.all(image[:,:,:3] == match[::-1],axis=2))
            assert 75 < len(xs) < 180
            error = abs(xs.mean()+0.5-30-point(i,frame/24))
            assert error < 0.41,(frame,i,error,xs.mean()+0.5,30+point(i,frame/24))
            assert abs(ys.mean()+0.5-(20+40*i)) < 0.1
            worst = max(worst,error)
    return worst

if (root/"Edited.html").exists():
    initial,applied,second = map(read,("Before","Edited","Reopened"))
    assert set(initial) == set(range(96))
    assert all(initial[f] == applied[f] for f in list(range(25))+list(range(90,96)))
    assert sum(initial[f] != applied[f] for f in range(96)) > 55
else:
    applied,second = map(read,("Chat","Panel"))
assert applied == second
error = verify(applied)
print(f"PASS T09 OUTPUT: 96 frames × 3 independently predicted RGB centroids; worst {error:.4f}px, second player byte-identical.")
