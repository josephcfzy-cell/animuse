"""Independent proof: run the emitted JS and inspect decoded compositor output."""
from pathlib import Path
import sys, math, statistics, hashlib
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

out=Path(sys.argv[1]); w,h=480,270
def frames(name):
    f=out/(name+'.html')
    _,svg,meta=render.extract(f)
    assert (meta['w'],meta['h'],meta['n'],meta['fps'])==(w,h,49,24)
    yield from render.frames(f,svg,w,h,1,range(48))
def points(blob,colour):
    i=blob.find(colour)
    while i!=-1:
        if i%4==0: yield (i//4%w+0.5,i//4//w+0.5)
        i=blob.find(colour,i+1)
def preview(blob,name):
    Image.frombytes('RGBA',(w,h),blob,'raw','BGRA').save(out/(name+'.png'))
red=bytes([0x7A,0x46,0xF8,0xff]); green=bytes([0xC9,0xEA,0x20,0xff])
errs=[]; signatures=[]
for stem,col,absent,dy in [('03-Host-Before',red,green,0.0),('04-Host-Refreshed',green,red,-0.72)]:
    rows=[]
    for n,blob in frames(stem):
        if n in (0,6,12): preview(blob,stem+'-%02d'%n)
        rows.append(hashlib.sha256(blob).digest())
        assert not list(points(blob,absent))
        pts=list(points(blob,col))
        a=math.pi*n/24
        first=(243+129*math.cos(a),136+70*math.sin(a))
        other=(242.16-129*math.cos(a),132+dy-70*math.sin(a))
        for q in (first,other):
            region=[p for p in pts if math.dist(p,q)<12]
            assert len(region)>30,(stem,n,q,len(region))
            centroid=tuple(map(statistics.mean,zip(*region)))
            errs.append(math.dist(q,centroid))
    assert len(rows)==48 and len(set(rows))==48
    signatures.append(rows)
assert all(a!=b for a,b in zip(*signatures))
assert max(errs)<0.4,max(errs)
local=[hashlib.sha256(blob).digest() for _,blob in frames('05-Host-Local')]
assert local==signatures[-1], 'Unlink changed exported pixels'
print('PASS nested JS / librsvg: 144 decoded host frames; 192 analytically predicted instance positions, max %.4f px; every refreshed frame changed from old colour; all 48 after unlink byte-identical.'%max(errs))

# The local instance has a keyed X override and uses the original Y clock.
# No shared state, pose sampling or interpolation code from the Swift runner.
local_errors = []
paired = []
for n, blob in frames("local-paired"):
    pts = list(points(blob, green))
    assert not list(points(blob, red)) and len(pts) > 600
    for x in (120,360):
        target = (x,87 + n*2)
        region = [p for p in pts if math.dist(p,target) < 14]
        assert len(region) > 300
        centroid = tuple(map(statistics.mean,zip(*region)))
        local_errors.append(math.dist(target,centroid))
    paired.append(hashlib.sha256(blob).digest())
assert len(set(paired)) == 48 and max(local_errors) < 0.4
assert paired == [hashlib.sha256(blob).digest() for _,blob in frames("local-released")]
print('PASS local references: 96 independent HTML/JS frames; 96 predicted positions, max %.4f px; 48/48 released frames byte-identical.' % max(local_errors))

# Controlled file-backed actor, then two independently acted shot copies.
# Their colored Switch artwork is intentionally disjoint from the sleeve.
# Composite two authored viewpoints and compare every released pixel within
# each renderer (no cross-renderer quantization assumptions for skinning).
import json

takes = out / "Performances"
seen = {}
for phase in ("before", "saved", "detached"):
    page = takes / (phase + ".html")
    _, svg, clock = render.extract(page)
    assert (clock["w"], clock["h"], clock["fps"]) == (240, 120, 24)
    shut = (40, 77, 239) if phase == "before" else (0, 137, 110)
    count = 0
    for n, html in render.frames(page, svg, 240, 120, 1, range(24)):
        raw = (takes / f"{phase}-{n}.svg").read_text(encoding="utf-8")
        assert raw.count("</svg>") == 1
        render.setup(raw.replace("</svg>", '<g id="cam"/></svg>'), 240, 120)
        _, image = render.frame(json.dumps([0, {}]))
        for kind, data in (("HTML", html), ("SVG", image)):
            rgb = Image.frombytes("RGBA", (240,120), data, "raw", "BGRA").convert("RGB")
            # One take changes mouth at exactly frame 12. The other tracks the
            # master's recolor and drawing reorder. No third actor on the shelf.
            left = shut if n < 12 else (235, 67, 207)
            assert rgb.getpixel((112,102)) == left, (phase, kind, n, rgb.getpixel((112,102)), left)
            assert rgb.getpixel((202,102)) == shut, (phase, kind, n, rgb.getpixel((202,102)), shut)
            assert rgb.getpixel((81,76)) not in (shut, (235,67,207)), (phase, kind, n, "shelf leak")
            if phase == "saved":
                seen[kind,n] = hashlib.sha256(data).digest()
            if phase == "detached":
                assert seen[kind,n] == hashlib.sha256(data).digest(), (kind,n,"releasing changed pixels")
        count += 1
    assert count == 24
print("PASS saved-rig playback: 72 HTML + 72 SVG frames; 432 independent mouth/shelf probes, all 48 release frames byte-identical within their renderer.")
