#!/usr/bin/env python3
"""Check four per-key phase profiles using the production player and separate SVG.
Input: the T09-Segments directory produced by StudioChatTests.
"""
import json
from pathlib import Path
import sys
import zipfile
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples/Cinema"))
import render

root = Path(sys.argv[1])
cases = ("segmentNoise","segmentOscillate","segmentSmooth","easeOutBounce")
fills = ((242,79,95),(90,232,188),(91,156,255),(255,195,93))
lattice = (0.0, 0.78, -0.66, 0.42, -0.91, 0.84, -0.35, 0.48, 0.0)

def smoother(t):
    # Bernstein form, separate from the production polynomial evaluation.
    return t**5+5*t**4*(1-t)+10*t**3*(1-t)**2

def shape(i, t):
    if i == 0:
        grid = min(7,int(t*8))
        ratio = smoother(t*8-grid)
        return t + .90*t*(1-t)*((1-ratio)*lattice[grid]+ratio*lattice[grid+1])
    if i == 1:
        step = min(2,int(3*t))
        val = smoother(3*t-step)
        return 1-val if step == 1 else val
    if i == 2:
        return smoother(t)
    if t < 4/11: return 121/16*t*t
    if t < 8/11: return 121/16*(t-6/11)**2+3/4
    if t < 10/11: return 121/16*(t-9/11)**2+15/16
    return 121/16*(t-21/22)**2+63/64

def read_player(name):
    path = root / (name+".html")
    _, svg, config = render.extract(path)
    assert config["n"] == 73 and config["w"] == 240 and config["h"] == 160
    return dict(render.frames(path,svg,240,160,1,list(range(72))))

before = read_player("Before")
chat = read_player("Chat")
panel = read_player("Panel")
assert chat == panel
assert all(before[f] == chat[f] for f in range(72) if not 24 < f < 48)
assert sum(before[f] != chat[f] for f in range(72)) >= 21

worst = 0
def verify(raw,frame):
    global worst
    pixels = np.frombuffer(raw,dtype=np.uint8).reshape(160,240,4)
    for i,rgb in enumerate(fills):
        hit = np.all(pixels[:,:,:3] == rgb[::-1],axis=2)
        ys,xs = np.nonzero(hit)
        assert 80 < len(xs) < 175
        t = frame/24
        offset = 24*t if t <= 1 else (112+40*(t-2) if t >= 2 else 24+88*shape(i,t-1))
        error = abs((xs+0.5).mean()-(40+offset))
        worst = max(worst,error)
        assert error < .24 and abs((ys+0.5).mean()-(25+i*36)) < .1,(frame,i,error)

for f,raw in chat.items(): verify(raw,f)
for label in ["Chat","Panel"]:
    with zipfile.ZipFile(root/f"{label}.animuse-pack") as pack:
        assert pack.testzip() is None
        project = json.loads(pack.read("project.json"))
    for i,layer in enumerate(project["layers"]):
        track = layer["anim"]["x"]
        assert track.get("modifier") is None and [k["time"] for k in track["keys"]] == [0,1,2,3]
        assert [k["easing"] for k in track["keys"]] == ["linear",cases[i],"linear","linear"]
    receipt=json.loads((root/f"{label}.receipt.json").read_text())
    assert receipt["state"]=="committed_in_document" and receipt["tools"]==["curve_ease"]*4 and not receipt["providerVerified"]
    for f in [0,24,28,32,36,40,44,48,60,71]:
        svg=(root/f"{label}-{f}.svg").read_text()
        if 'id="cam"' not in svg:
            i=svg.index(">",svg.index("<svg"))+1
            svg=svg[:i]+'<g id="cam">'+svg[i:]
            svg=svg.replace("</svg>","</g></svg>")
        render.setup(svg,240,160)
        _,raw=render.frame(json.dumps([f,{}]))
        verify(raw,f)
print(f"PASS T09 pixel output: two 72-frame HTML players byte-identical, 20 independent SVG poses; 49 unchanged frames outside the edited span, 4 color trajectories, maximum centroid error {worst:.4f}px.")
print("PASS T09 proof readback: both editable archives, outgoing styles for just four keys, actual named controller commits.")
