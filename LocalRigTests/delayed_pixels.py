"""Validate the accepted/reopened FK production HTML, not a Swift coordinate dump."""
from pathlib import Path
import math
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

html = Path(sys.argv[1])
_, svg, _ = render.extract(html)
images = dict(render.frames(html,svg,300,180,1,list(range(24))))
assert sorted(images) == list(range(24))
colors = [(244,92,84), (51,203,163), (111,129,238)]
worst = 0
for f, bgra in images.items():
    x=100+(4+f/4)/4+3*max(0,f-4)
    y=90+(8-f/4)/4-0.75*max(0,f-4)
    theta=math.radians((-6+f/2+2.5*min(24,f+2))/2)
    sx=35*(1+0.02*max(0,f-2))
    sy=25*(1-0.01*max(0,f-2))
    expected = [(x,y), (x+sx*math.cos(theta),y+sx*math.sin(theta)),
                (x-sy*math.sin(theta),y+sy*math.cos(theta))]
    samples = {rgb:[] for rgb in colors}
    for j in range(0,len(bgra),4):
        if bgra[j+3] != 255: continue
        rgb=tuple(bgra[j:j+3][::-1])
        assert rgb in samples, (f,rgb)
        i=j//4
        samples[rgb].append((i%300+0.5,i//300+0.5))
    for rgb, center in zip(colors,expected):
        pts=samples[rgb]
        assert len(pts)>36,(f,rgb,len(pts))
        actual=tuple(sum(axis)/len(pts) for axis in zip(*pts))
        err=math.dist(actual,center)
        worst=max(worst,err)
        assert err < 0.42,(f,rgb,actual,center,err)
print(f"PASS R16 exported HTML: 24 frames, 72 independent marker centroids, max error {worst:.4f} px.")
