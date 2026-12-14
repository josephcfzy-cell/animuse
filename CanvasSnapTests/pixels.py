"""Compare actual offline SVG/HTML rendered mark against an independent pixel statistic."""
import json, math, sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
out = Path(sys.argv[1])
file = out/'Snap-Align.html'
_, svg, meta = render.extract(file)
w,h = meta['w'],meta['h']
frames = dict(render.frames(file,svg,w,h,1,[0,24]))
def sample(blob,rgb):
    pts=[(i//4%w+0.5,i//4//w+0.5) for i in range(0,len(blob),4) if blob[i:i+4]==bytes((*rgb[::-1],255))]
    assert len(pts)>180, (len(pts),rgb)
    return tuple(sum(p)/len(pts) for p in zip(*pts))
target = tuple(json.loads((out/'Expected.json').read_text()))
before = sample(frames[0],(233,79,130))
after = sample(frames[24],(233,79,130))
assert math.dist(target,after)<0.35,(target,after)
assert math.dist(before,after)>1.5,(before,after)
assert sample(frames[0],(67,220,163))==sample(frames[24],(67,220,163))
print('PASS HTML runtime pixels: rounded grid pivot and stable isolated green mark')
