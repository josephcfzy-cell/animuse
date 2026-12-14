"""Decode the real HTML runtime and independently rasterize SVG. No Xcode or simulated device."""
from pathlib import Path
import math, sys, statistics, json
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1]); W,H=320,180

def sample(name, frames):
    f=root/(name+'.html')
    _,svg,d=render.extract(f)
    return dict(render.frames(f,svg,d['w'],d['h'],1,frames))

def pixels(blob,predicate):
    return [(i//4%W+0.5,i//4//W+0.5) for i in range(0,len(blob),4) if predicate(*blob[i:i+4])]

def colour(blob, rgba):
    ref=bytes(rgba)
    return [(i//4%W+0.5,i//4//W+0.5) for i in range(0,len(blob),4) if blob[i:i+4]==ref]

def middle(pts):
    return tuple(sum(p)/len(pts) for p in zip(*pts))

errors=[]
for name, reverse in [('Path-Calibration',False), ('Path-Reverse',True)]:
    frames=sample(name,list(range(48)))
    assert len(frames)==48 and len(set(frames.values()))==48
    for k,blob in frames.items():
        u=k/48
        a=colour(blob,(176,214,32,255)); b=colour(blob,(36,144,255,255))
        assert len(a)>125 and len(b)>20,(name,k,len(a),len(b))
        target=(289-244*u if reverse else 38+244*u,(47 if reverse else 52)+70*u)
        expected_tip=(target[0]+(-15 if reverse else 15),target[1])
        errors.extend([math.dist(middle(a),target),math.dist(middle(b),expected_tip)])
assert max(errors)<0.42,max(errors)
print(f'PASS 96 decoded forward/reverse frames, {len(errors)} centroid tests against analytic (not exported) targets, max {max(errors):.4f}px')
for label in ('Path-Bend','Path-Image','Path-Text'):
    frames=sample(label,[0,6,12,18,24,30,36,42])
    assert len(frames)==8 and len(set(frames.values()))>=4
    for k,blob in frames.items():
        pts=pixels(blob,lambda b,g,r,a: r>150 and g>115)
        assert len(pts)>90,(label,k,len(pts))
        radii=[math.hypot(x-160,y-90) for x,y in pts]
        low,high=(44,76) if label=='Path-Text' else (53,67)
        assert min(radii)>low and max(radii)<high,(label,k,min(radii),max(radii))
        if label=='Path-Bend' and k==0:
            assert any(x>200 and y>48 for x,y in pts)
            assert not any(x>200 and y<34 for x,y in pts)
    print(f'PASS {label}: true rendered pixels remain curved at eight orbit phases')
if (root/'Moon-Tide.html').is_file():
    _,svg,meta=render.extract(root/'Moon-Tide.html')
    assert meta['n']==145 and meta['w']==640 and meta['h']==360
    hero=sample('Moon-Tide',[0,12,24,36,48,60,72,84,96,108,120,132,143])
    assert len(set(hero.values()))==13
    print('PASS Moon-Tide: 13 distinct rendered poses in 6s/24fps editable film')
