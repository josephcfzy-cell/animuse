"""Validate actual exported art against the independent analytic trajectory."""
from pathlib import Path
import math
import sys
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render
source = Path(sys.argv[1]) / 'Orbit.html'
_, svg, data = render.extract(source)
checked = 0
for n, pixels in render.frames(source, svg, 640, 360, 1, list(range(49)) + [60,95]):
    plane = np.frombuffer(pixels, dtype=np.uint8).reshape(360,640,4)
    y,x=np.where((plane[:,:,2]>200) & (plane[:,:,1]>110) & (plane[:,:,0]<180))
    theta = 2*math.pi*min(n,48)/48
    assert len(x)>600
    assert abs(float(x.mean())+.5-320-80*math.cos(theta))<.28, n
    assert abs(float(y.mean())+.5-180-80*math.sin(theta))<.28, n
    checked += 1
assert checked == 51
print('PASS Lua → Swift → SVG: 51 independently decoded frames, trajectory-centre error <0.28 px on both axes.')
