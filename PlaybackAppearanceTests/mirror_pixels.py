"""Independent image audit of the R24 native and AI controller archives."""
import ctypes as c
from pathlib import Path
from math import cos, sin, radians, dist
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1])
w, h = 320, 180
paths = ("Before", "Editor", "Quick", "Chat", "Panel")
def html(name):
    page = root / (name + ".html")
    _, svg, _ = render.extract(page)
    frames = dict(render.frames(page, svg, w, h, 1, list(range(48))))
    assert sorted(frames) == list(range(48)), name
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
    # Premultiplied BGRA. Sum each marker's coverage including AA boundary
    # pixels. Neither rig data nor the Swift solver is read by this script.
    accum = [[0.,0.,0.], [0.,0.,0.]]
    for i in range(0,len(data),4):
        b,g,r,a = data[i:i+4]
        if not a: continue
        x,y = (i//4)%w, (i//4)//w
        row = accum[int(g>r)]
        row[0] += (x+.5)*a
        row[1] += (y+.5)*a
        row[2] += a
    assert min(row[-1] for row in accum) > 255*12, accum
    return [(x/m,y/m) for x,y,m in accum]

# Root at f12 is (167,90), rotated by 12 degrees. The independently
# observed original pixels are the oracle for each opposing tip.
def reflect(point):
    ax, ay = cos(radians(12)),sin(radians(12))
    x,y = point
    d = (x-167)*ax + (y-90)*ay
    return x-2*d*ax,y-2*d*ay

original = html("Before")
_, template, _ = render.extract(root / "Before.html")
render.setup(template,w,h)
standalone = {i:svg("Before",i) for i in [0,11,12,13,47]}
initial = centers(original[12])
desired = [reflect(x) for x in initial[::-1]]
assert all(dist(a,b)>12 for a,b in zip(initial,desired)), (initial,desired)
largest = 0.0
for path in paths[1:]:
    actual = html(path)
    changed = [i for i in range(48) if actual[i] != original[i]]
    assert changed == [12], (path,changed)
    if path == "Editor": approved = actual
    else: assert approved == actual, path
    for frame in standalone:
        still = svg(path,frame)
        assert (still != standalone[frame]) == (frame==12), (path,frame)
        if frame != 12: continue
        for rendered in [still,actual[frame]]:
            error = max(dist(a,b) for a,b in zip(centers(rendered),desired))
            largest = max(largest,error)
            assert error < 0.25,(path,centers(rendered),desired,error)
print("PASS R24 OUTPUT: 5×48 HTML frames, 5×5 independent SVGs, both skin markers reflected; native and both AI routes identical, only f12 differs; worst centroid error %.4f px." % largest)
