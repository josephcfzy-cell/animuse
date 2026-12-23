"""Independent offline raster checks. Only the project's own generated HTML runs."""
from pathlib import Path
import sys
from xml.etree import ElementTree as ET

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render

root=Path(sys.argv[1])
def raster(path,width=320,height=180):
    # Namespace-safe, inert wrapper for render.frame's required camera ID.
    svg=ET.fromstring(path.read_bytes())
    cam=ET.Element("{http://www.w3.org/2000/svg}g",id="cam")
    cam[:]=list(svg)
    svg[:]=[cam]
    render.setup(ET.tostring(svg),width,height)
    return render.frame("[0,{}]")[1]

def pixel(data,x,y,width=320):
    i=4*(y*width+x)
    b,g,r,a=data[i:i+4]
    return r,g,b,a

def alpha(data,x,y):
    return data[4*(y*320+x)+3]

def inspect_ai():
    before=raster(root/"smil-0.svg",160,90)
    after=raster(root/"smil-1.svg",160,90)
    still=raster(root/"svgArt-0.svg",160,90)
    assert pixel(before,60,55,160)[:3]==(32,128,238)
    assert pixel(after,60,55,160)[3]==0
    assert pixel(before,80,48,160)[3]==0
    a=pixel(after,80,48,160)
    assert 125<=a[3]<=130 and a[2]>110, a
    assert pixel(still,60,41,160)[:3]==(235,96,16)
    decorated=raster(root/"svgPaint.svg",160,90)
    def fill(x):
        return pixel(decorated,x,45,160)
    assert fill(45)[3]==0 and fill(53)[0]>fill(53)[2] and fill(70)[0]<fill(70)[2]
    assert 201<=fill(62)[3]<=210 and fill(95)[0]>235 and fill(112)[0]<50
    print("PASS svgArt controllers: editable gradient stops, clip and radial focus decoded from the accepted proposal after reopen.")
    print("PASS L20/21 AI: selected arc, both sides of translated + morphed + stepped-opacity carrier decoded from reopened exports.")
if (root/"smil-0.svg").exists():
    inspect_ai()
    raise SystemExit(0)

source=raster(root/"source-still.svg")
still=raster(root/"still.svg")
delta=sum(abs(a-b) for a,b in zip(source,still))
assert delta/(320*180*4)<0.4,delta
assert pixel(still,70,67)==(0,169,188,255)
assert pixel(still,70,25)[3]==0
assert pixel(still,70,40)[0]>190
print("PASS arcs: standalone vs source librsvg channel MAE %.5f"%(delta/(320*180*4)))
frames=[raster(root/f"frame-{i}.svg") for i in range(72)]
html=root/"motion.html"
_,svg,data=render.extract(html)
runtime=dict(render.frames(html,svg,320,180,1,list(range(72))))
def inspect(i,raw):
    t=i/24
    progress=max(0,t-.25)
    phase=1 if progress>=2 else progress%1
    x=50+(phase*192 if phase<=.25 else 48+(phase-.25)*128)
    y=110-80*min(progress,1)
    opacity=128 if .5<=progress<.75 else 255
    assert abs(alpha(raw,round(x),134)-opacity)<=1,(i,x,y,pixel(raw,round(x),134))
    tip=next(j for j in range(150) if alpha(raw,round(x),j)>20)
    assert abs(tip-y)<3,(i,x,y,tip)
    if i==6:
        assert pixel(raw,280,45)[:3]==(249,96,40)
        assert not alpha(raw,255+13,130)
    if i==18:
        assert pixel(raw,278,52)[:3]==(249,96,40)
        assert alpha(raw,255+13,130)==255
    if i==36:
        assert pixel(raw,260,65)[:3]==(249,96,40)
        assert not alpha(raw,255+13,130)
for i,raw in enumerate(frames):
    inspect(i,raw)
    inspect(i,runtime[i])
edited=raster(root/"edited.svg")
assert alpha(frames[30],50,55)==255 and alpha(edited,50,55)==0
assert alpha(frames[30],50,135)==alpha(edited,50,135)==255
print("PASS decoded pixels: 72 production SVG + 72 HTML frames, %d unique poses; keyTimes, cycle reset, freeze, rotated pivot, spline, opacity step, reopened point edit."%len(set(frames)))
# The production picker fits the longest side at 90% and centres it.
# Reference: same source definition tree, untouched path and gradient values.
reference=ET.fromstring((root/"selected.svg").read_bytes())
reference.set("viewBox","-10 -10 200 200")
reference.set("width","200")
reference.set("height","200")
holder=ET.Element("{http://www.w3.org/2000/svg}g",id="cam")
holder[:]=list(reference)
reference[:]=[holder]
render.setup(ET.tostring(reference),200,200)
sourcepaint=render.frame("[0,{}]")[1]
paint=raster(root/"selected-before.svg",200,200)
repaint=raster(root/"selected-after.svg",200,200)
mae=sum(abs(a-b) for a,b in zip(sourcepaint,paint))/(200*200*4)
assert mae<0.4,mae
def probe(data,x,y=100):
    return pixel(data,x,y,200)
assert probe(paint,22)[3]==0 and probe(paint,60,62)[3]==0
assert probe(paint,40)[0]>probe(paint,40)[2] and probe(paint,80)[0]<probe(paint,80)[2]
assert 201<=probe(paint,60)[3]<=208
assert probe(paint,133)[0]>245 and probe(paint,171)[0]<35
assert probe(paint,30)[3]>215 and probe(repaint,30)[3]==0
assert probe(paint,40)[1]==0 and probe(repaint,40)[1]>245
assert probe(paint,97)[3]==0 and probe(repaint,97)[3]>245
assert all(probe(paint,x,y)==probe(repaint,x,y) for x in range(108,182) for y in range(60,140))
print("PASS svgArt pixels: selected source vs reopened channel MAE %.5f, transformed clip, 3-stop alpha, radial focus, mask moved +12px and stop colors edited; independent radial layer unchanged."%mae)
# Restrict the denominator to changed/painted pixels: mostly transparent
# canvas must not hide a reversed gradient or a solid line in place of dashes.
if (root/"source-rich.svg").exists():
    a,b=raster(root/"source-rich.svg"),raster(root/"rich.svg")
    active=[i for i in range(0,len(a),4) if a[i+3] or b[i+3]]
    error=[max(abs(a[i+k]-b[i+k]) for k in range(4)) for i in active]
    assert len(active)>200 and max(error)<=8 and sum(error)/len(active)<0.75
    print("PASS rotated/mirrored grouped paint and restarted dashes: %d painted pixels, maximum channel error %d/255."%(len(active),max(error)))
if (root/"source-pen.svg").exists():
    a,b=raster(root/"source-pen.svg"),raster(root/"pen.svg")
    active=[i for i in range(0,len(a),4) if a[i+3] or b[i+3]]
    error=[max(abs(a[i+k]-b[i+k]) for k in range(4)) for i in active]
    assert len(active)>450 and sum(error)/len(active)<3 and sum(e>32 for e in error)<len(active)*.02
    print("PASS editable gradient centreline: %d painted pixels, mean maximum channel error %.3f/255."%(len(active),sum(error)/len(active)))
