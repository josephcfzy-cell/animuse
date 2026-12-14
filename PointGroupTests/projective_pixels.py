#!/usr/bin/env python3
"""Independent homography and disjoint Bernstein-segment/raster oracle."""
import json
from pathlib import Path
import sys
import zipfile
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples/Cinema"))
import render

root = Path(sys.argv[1])
labels = ["Native","Base"] + (["Chat","Panel"] if "--ai" in sys.argv else [])
a = np.array([[32,32],[416,32],[416,208],[32,208]],float)
b = np.array([[55,42],[415,18],[330,246],[127,189]],float)
matrix = []
for (x,y),(X,Y) in zip(a,b):
    matrix.extend([[x,y,1,0,0,0,-X*x,-X*y],[0,0,0,x,y,1,-Y*x,-Y*y]])
H = np.r_[np.linalg.solve(matrix,b.ravel()),1].reshape(3,3)
inverse = np.linalg.inv(H)
def project(q,M=H):
    z = np.c_[q,np.ones(len(q))] @ M.T
    return z[:,:2]/z[:,2:]
assert np.max(np.abs(project(a)-b)) < 1e-9

knots = [np.array([[32,32],[160,8],[288,204],[416,208]]),np.array([[416,208],[224,56],[32,208]])]
def curve(q,t):
    t = np.asarray(t)[:,None]
    if len(q)==3:
        return (1-t)**2*q[0]+2*(1-t)*t*q[1]+t**2*q[2]
    return (1-t)**3*q[0]+3*(1-t)**2*t*q[1]+3*(1-t)*t**2*q[2]+t**3*q[3]

grid = np.linspace(0,1,2049)
peak = 0
samples = 0
def geometry(label, f):
    global peak, samples
    data = json.loads((root/f"{label}-{f}.json").read_text())
    assert 8 <= len(data) <= 153 and all(len(c)==6 for c in data[1:])
    projected = label == "Base" or f in (24,39)
    shift = -10 if label != "Base" and f >= 42 else 0
    ends = np.array([c[-2:] for c in data])
    if projected: ends=project(ends,inverse)
    else: ends[:,1] -= shift
    j = int(np.argmax(ends[:,0]))
    assert 1 <= j < len(ends)-1 and abs(ends[j,0]-416)<1e-6
    for i,c in enumerate(data[1:]):
        side = int(i>=j)
        start,end = (ends[i:i+2,0]-32)/384
        if side: start,end = 1-start,1-end
        assert -1e-8 <= start < end <= 1+1e-8
        path = np.r_[data[i][-2:],c].reshape(4,2)
        actual = curve(path,grid)
        ref = curve(knots[side],start+(end-start)*grid)
        if projected: ref=project(ref)
        else: ref=ref+[0,shift]
        err = np.linalg.norm(actual-ref,axis=1).max()
        assert err <= (.0200001 if projected else 1e-7),(label,f,i,err)
        peak = max(peak,err)
        samples += len(grid)
    return data

def image(data):
    return np.frombuffer(data,np.uint8).reshape(272,480,4)
def standalone(label,f):
    svg=(root/f"{label}-{f}.svg").read_text()
    if 'id="cam"' not in svg:
        i = svg.index(">",svg.index("<svg"))+1
        svg=svg[:i]+'<g id="cam">'+svg[i:]
        svg=svg.replace("</svg>","</g></svg>")
    render.setup(svg,480,272)
    return image(render.frame(json.dumps([f,{}]))[1])

line = np.concatenate([curve(k,grid) for k in knots])
target = project(line)
verified = 0
def compare(data,f,static):
    global verified
    projected = static or f in (24,39)
    poly = target if projected else line + [0,-10 if f >= 42 else 0]
    mask = Image.new("L",(480,272))
    ImageDraw.Draw(mask).polygon(list(map(tuple,poly)),fill=255)
    inside = np.asarray(mask.filter(ImageFilter.MinFilter(7))) == 255
    outside = np.asarray(mask.filter(ImageFilter.MaxFilter(7))) == 0
    ink = np.all(data == [207,230,130,255],axis=2)
    assert inside.sum()>1000 and ink[inside].all() and not ink[outside].any(), (f,inside.sum(),ink[inside].sum(),ink[outside].sum())
    assert np.all(data[238 if (f>=42 and not static) else 248,460] == [152,104,216,255])
    verified += int(inside.sum()+outside.sum())
for label in labels:
    with zipfile.ZipFile(root/(label+".animuse-pack")) as z:
        assert z.testzip() is None
        assert len(json.loads(z.read("project.json"))["layers"]) == 1
    if label in ["Chat","Panel"]:
        receipt=json.loads((root/(label+".receipt.json")).read_text())
        assert receipt["tools"] == ["point_perspective"] and receipt["layerDelta"]==0 and not receipt["providerVerified"]
    p=root/(label+".html")
    _,svg,metadata=render.extract(p)
    frames=dict(render.frames(p,svg,480,272,1,list(range(48))))
    assert len(frames)==48
    if label=="Native": baseline=frames
    if label in ["Chat","Panel"]: assert frames == baseline
    if label!="Base":
        assert len(set(frames.values()))>=26
        assert frames[24]==frames[39] and frames[24]!=frames[42] and frames[0]!=frames[12]
    for f in (0,24,39,42,47):
        geometry(label,f)
        compare(image(frames[f]),f,label=="Base")
        compare(standalone(label,f),f,label=="Base")
print(f"PASS D04 OUTPUT: {samples} curve samples max local error {peak:.9f}px; {48*len(labels)} player frames, {5*len(labels)} SVGs, {verified} interior/exterior pixels verified.")
