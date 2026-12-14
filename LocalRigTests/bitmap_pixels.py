"""Independent image audit of the R06 native and AI controller archives."""
import ctypes as c
from pathlib import Path
from math import dist
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1])
w, h = 320, 180
controller = "--controller" in sys.argv
paths = ("Before", "Editor", "Chat", "Panel") if controller else ("Before", "Editor")
def html(name):
    page = root / (name + ".html")
    _, svg, _ = render.extract(page)
    frames = dict(render.frames(page, svg, w, h, 1, list(range(18))))
    assert sorted(frames) == list(range(18)), name
    return frames

def svg(name, frame):
    raw = (root / ("%s-%d.svg" % (name,frame))).read_bytes()
    r, cairo = render.rsvg, render.cairo
    handle = r.rsvg_handle_new_from_data(raw, len(raw), None)
    assert handle, (name,frame)
    surface = cairo.cairo_image_surface_create(0,w,h)
    context = cairo.cairo_create(surface)
    try:
        box = (c.c_double * 4)(0,0,w,h)
        assert r.rsvg_handle_render_document(handle, context, box, None)
        cairo.cairo_surface_flush(surface)
        assert cairo.cairo_surface_status(surface) == 0
        return c.string_at(cairo.cairo_image_surface_get_data(surface), w*h*4)
    finally:
        cairo.cairo_destroy(context)
        cairo.cairo_surface_destroy(surface)
        render.glib.g_object_unref(handle)

def centers(data):
    # Distinct windows separated by 56px. No project or runtime motion data
    # is read: use the coverage in the decoded alpha plane.
    accum = [[0.,0.,0.] for _ in range(3)]
    for i in range(3,len(data),4):
        a = data[i]
        if not a: continue
        x,y = ((i-3)//4)%w, ((i-3)//4)//w
        row = accum[int(x>=132)+int(x>=188)]
        row[0] += (x+.5)*a
        row[1] += (y+.5)*a
        row[2] += a
    assert min(row[-1] for row in accum) > 255*12, accum
    return [(x/m,y/m) for x,y,m in accum]

original = html("Before")
_, template, _ = render.extract(root / "Before.html")
render.setup(template,w,h)
ref = centers(original[6])
approved = html("Editor")
assert len(set(original.values())) == 1
assert ref == [(104.,90.),(160.,90.),(216.,90.)],ref
def compare(a,b):
    return max(dist(x,y) for x,y in zip(a,b))

samples = [centers(approved[i]) for i in range(18)]
# Unchanged bind frame; both outer discs shift in opposite directions,
# while the middle marker is stationary before the pin starts and shifts
# independently after f6. Disc width makes centroid shift slightly smaller
# than the precise center vertex's 22px displacement.
assert compare(samples[6],ref)<0.15,samples[6]
for i,(a,b,d) in enumerate(samples):
    t = min(i,12)-6
    assert abs(a[1]-90-2*t)<0.6 and abs(d[1]-90+2*t)<0.6,(i,a,d)
    assert max(abs(q[0]-ref[k][0]) for k,q in enumerate([a,b,d])) < 0.3,(i,a,b,d)
    if i<=6: assert abs(b[1]-90)<0.15,(i,b)
    if 6<i<=12: assert b[1] > samples[i-1][1][1]+0.25,(i,b)
    if i>=12: assert 108<b[1]<112 and b==samples[12][1],(i,b)
print("PASS R06 OUTPUT: 2×18 HTML frames, three PNG marker centroids, f6 bind unchanged, f12 y=%.3f / %.3f / %.3f px with independent pin displacement." % tuple(x[1] for x in samples[12]))
if controller:
    maxerror = 0.
    for path in paths:
        frames = original if path=="Before" else approved if path=="Editor" else html(path)
        if path in ["Chat","Panel"]: assert approved == frames,path
        for i in [0,6,12]:
            raster = svg(path,i)
            error = compare(centers(raster),centers(frames[i]))
            assert error<0.25,(path,i,centers(raster),centers(frames[i]))
            maxerror = max(error,maxerror)
    print("PASS R06 AI OUTPUT: 4×18 HTML frames and 4×3 standalone SVGs, native, chat and AI panel HTML byte-identical after rasterization, SVG/HTML marker error %.4f px." % maxerror)
