#!/usr/bin/env python3
"""Read emitted native packages, HTML and standalone SVG. No planner stubs."""
import sys, json, zipfile
from pathlib import Path
import numpy as np

root = Path(sys.argv[1])
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples/Cinema"))
import render

stops = [0,6,16,30,48]
witness = [37,45,100,175,205]
keyFrames = [0,6,7,10,13,16,19,22,25,28,30,48]
samples = [0,6,7,9,13,16,29,30,42]

def orig(i,f):
    j = next(j for j,hi in enumerate(stops[1:]) if f <= hi)
    r = (f-stops[j])/(stops[j+1]-stops[j])
    travel = witness[j]*(1-r)+witness[j+1]*r
    return (travel if i == 0 else 155-0.6*travel)+40

def ref(f):
    if f < 6 or f >= 30: return f
    if f <= 6: return 6
    return 7 + 3*((f-7)//3)

def player(name):
    source = root/(name+".html")
    _, svg, data = render.extract(source)
    assert [data[x] for x in ["n","w","h","fpsNumerator","fpsDenominator"]] == [49,300,140,24000,1001]
    return dict(render.frames(source,svg,300,140,1,list(range(48))))

err = 0
def verify(frame, f):
    global err
    bgra = np.frombuffer(frame,np.uint8).reshape(140,300,4)
    for i,bgr in enumerate([(87,182,255),(203,234,92)]):
        y,x = np.nonzero(np.all(bgra[:,:,:3] == bgr,axis=2))
        assert 180 < len(x) < 270
        discrepancy = abs(x.mean()+0.5-orig(i,ref(f)))
        err = max(err,discrepancy)
        assert discrepancy <= .55 and abs(y.mean()+0.5-(45+i*45)) < .2,(i,f,discrepancy)

before, chat, panel = (player(s) for s in ["Before","Chat","Panel"])
assert chat == panel
unchanged = [f for f in range(48) if f < 6 or f >= 30]
assert all(before[f] == chat[f] for f in unchanged)
assert all(chat[f] == before[ref(f)] for f in range(48))
assert 15 <= sum(chat[f]!=before[f] for f in range(48)) <= 18
for f,data in chat.items(): verify(data,f)

for name in ("Chat","Panel"):
    with zipfile.ZipFile(root/(name+".animuse-pack")) as z:
        assert z.testzip() is None
        p = json.loads(z.read("project.json"))
    for layer in p["layers"]:
        keys = layer["anim"]["x"]["keys"]
        assert [round(k["time"]*24000/1001) for k in keys] == keyFrames
        assert [k["easing"] for k in keys] == ["linear"]+["segmentStep"]*9+["linear","linear"]
    receipt = json.loads((root/(name+".receipt.json")).read_text())
    assert receipt["tools"] == ["curve_hold_frames"] and not receipt["providerVerified"]
    for f in samples:
        svg = (root/f"{name}-{f}.svg").read_text()
        if 'id="cam"' not in svg:
            i = svg.index(">",svg.index("<svg"))+1
            svg = svg[:i]+'<g id="cam">'+svg[i:]
            svg = svg.replace("</svg>","</g></svg>")
        render.setup(svg,300,140)
        _, frame = render.frame(json.dumps([f,{}]))
        verify(frame,f)
print("PASS T10 REOPEN: two actual controller packages retain stepped rational ticks, end keys, and independent reopen CRC.")
print(f"PASS T10 OUTPUT: 48 frames per player (two equivalent routes), 18 SVG poses, exactly held source frames and 24 unchanged out-of-range frames, centroid error {err:.4f}px.")
