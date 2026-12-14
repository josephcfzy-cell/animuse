"""Reopen projected O07 SVGs and trace pixel rays against independent art.
Uses the system's real librsvg/Cairo, not Animuse's camera, parser or matrices.
Usage: python3 FrameDeliveryTests/perspective.py PATH_TO_PROOF [--controller]
"""
import ctypes as c
from pathlib import Path
import math
import json
import sys
import xml.etree.ElementTree as ET
import zipfile
import numpy as np
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1])
W, H = 320, 200
focal = 160 / math.tan(math.pi/6)
metres = 10/focal
yy,xx = np.mgrid[:H,:W].astype(float)
xx = (xx+.5-W/2)/focal
yy = (yy+.5-H/2)/focal
render.setup('<svg xmlns="http://www.w3.org/2000/svg"><g id="cam"/></svg>',W,H)

def decode(raw,scale=1):
    width,height = round(W*scale),round(H*scale)
    # Pass the original XML bytes directly; no browser layout or DOM edits.
    h = render.rsvg.rsvg_handle_new_from_data(raw,len(raw),None)
    assert h
    s = render.cairo.cairo_image_surface_create(0,width,height)
    ctx = render.cairo.cairo_create(s)
    try:
        viewport = (c.c_double*4)(0,0,width,height)
        assert render.rsvg.rsvg_handle_render_document(h,ctx,viewport,None)
        render.cairo.cairo_surface_flush(s)
        assert not render.cairo.cairo_surface_status(s)
        assert render.cairo.cairo_image_surface_get_stride(s) == width*4
        buf = c.string_at(render.cairo.cairo_image_surface_get_data(s),width*height*4)
        return Image.frombytes("RGBA",(width,height),buf,"raw","BGRA")
    finally:
        render.cairo.cairo_destroy(ctx)
        render.cairo.cairo_surface_destroy(s)
        render.glib.g_object_unref(h)

def save_preview(actual,path):
    # The channel probes deliberately compare Cairo's premultiplied bytes.
    # PNG stores straight alpha; do not darken translucent previews twice.
    Image.frombytes("RGBa",actual.size,actual.tobytes()).convert("RGBA").save(path)

def rays(frame,scale=1):
    # Eye orbits a fixed target (0,0,10m); roll then pitch then yaw.
    yaw,pitch,roll = map(math.radians,(-24+4*frame,-12,4))
    cx,sx = math.cos(yaw), math.sin(yaw)
    cy,sy = math.cos(pitch), math.sin(pitch)
    cz,sz = math.cos(roll), math.sin(roll)
    if scale==1:
        X,Y = xx,yy
    else:
        Y,X = np.mgrid[:round(H*scale),:round(W*scale)].astype(float)
        X,Y = ((X+0.5)/scale-W/2)/focal,((Y+0.5)/scale-H/2)/focal
    u,v = X*cz-Y*sz, Y*cz+X*sz
    z = cy-v*sy
    rx,ry,rz = u*cx+z*sx, v*cy+sy, z*cx-u*sx
    def cast(depth):
        t = (depth-10+10*cy*cx)/rz
        return 160+(rx*t-10*cy*sx)/metres, 100+(ry*t-10*sy)/metres
    return cast

def oracle(frame):
    cast = rays(frame)
    img = np.zeros((H,W,4),np.uint8)
    x,y = cast(12)
    edge = np.minimum.reduce([x-49,262-x,y-37,168-y])
    img[edge>0] = (32,57,99,255)
    img[np.abs(edge)<2] = (70,213,239,255)
    safe = np.abs(np.abs(edge)-2)>1.45
    x,y = cast(9)
    rim = (np.hypot((x-129-2*frame)/57,(y-93)/42)-1)*42
    mx,my = cast(11)
    slit = np.minimum.reduce([mx-115-frame,184+frame-mx,my-45,154-my])
    img[(rim<0)&(slit>0)] = (255,97,80,255)
    safe &= (np.abs(rim)>1.5)&(np.abs(slit)>1.55)
    x,y = cast(8.75)
    u = (x-46)/68
    edge = np.minimum(y-72+118*u*(1-u),72-y)
    img[edge>0] = (59,224,143,255)
    safe &= np.abs(edge)>2.55
    x,y = cast(8.5)
    t = np.clip((x-68)/180,0,1)
    edge = np.hypot(x-68-180*t,y-160)-(1+5.5*t)
    img[edge<0] = (255,205,71,255)
    safe &= np.abs(edge)>1.5
    return img,safe

def ideal(frame, depth, pts):
    # Forward pinhole intersection for subpixel checks, expressed in an
    # optical basis computed independently by cross products.
    a,b,t = map(math.radians,(-24+4*frame,-12,4))
    axis = np.array([math.sin(a)*math.cos(b),math.sin(b),math.cos(a)*math.cos(b)])
    eye = np.array([0.,0.,10.])-10*axis
    u = np.cross([0.,1.,0.],axis)
    u /= np.linalg.norm(u)
    v = np.cross(axis,u)
    right = math.cos(t)*u+math.sin(t)*v
    down = math.cos(t)*v-math.sin(t)*u
    world = np.column_stack([(pts-[160,100])*metres,np.full(len(pts),depth)])
    delta = world-eye
    return np.column_stack([delta@right,delta@down])*focal/(delta@axis)[:,None]+[160,100]

def fit(frame, depth, path, splines):
    # Each source span is split at dyadic parameters. Recover the split
    # points from the XML's endpoints only; independently test the handles
    # and the interior against perspective *after* evaluating the source.
    import re
    values = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?",path)]
    points = np.array(values).reshape(-1,2)
    assert len(points)==3*path.count("C")+1
    def bezier(t,controls):
        t = t[:,None]
        if len(controls)==3:
            a,b,c = controls
            return (1-t)**2*a+2*t*(1-t)*b+t*t*c
        a,b,c,d = controls
        return (1-t)**3*a+3*(1-t)**2*t*b+3*t*t*(1-t)*c+t**3*d
    pos = 0
    worst = 0.0
    count = 0
    for source in splines:
        model = np.array(source)
        grid = np.linspace(0,1,257)
        samples = ideal(frame,depth,bezier(grid,model))
        i = 0
        while i<256:
            segment = points[pos:pos+4]
            j = np.linalg.norm(samples-segment[-1],axis=1).argmin()
            assert j>i and np.linalg.norm(samples[j]-segment[-1])<0.001
            t = np.linspace(0,1,129)
            ref = ideal(frame,depth,bezier((i+(j-i)*t)/256,model))
            error = np.linalg.norm(ref-bezier(t,segment),axis=1)
            worst = max(worst,float(error.max()))
            count += len(t)
            i = j
            pos += 3
    assert pos == len(points)-1 and worst<0.051, (frame,depth,worst)
    return count,worst

def curves(f, by_color):
    k = 0.5522847498
    oval = np.array([[(0,-1),(k,-1),(1,-k),(1,0)],[(1,0),(1,k),(k,1),(0,1)],
                     [(0,1),(-k,1),(-1,k),(-1,0)],[(-1,0),(-1,-k),(-k,-1),(0,-1)]])
    oval = oval*[57,42]+[129+2*f,93]
    return [fit(f,9,by_color["#FF6150"],oval),
            fit(f,8.75,by_color["#3BE08F"],[[(46,72),(80,13),(114,72)]])]

def frames(name):
    with zipfile.ZipFile(root/name) as z:
        assert z.testzip() is None
        assert z.namelist() == [f"frame_{i:05d}.svg" for i in range(13)]
        return [z.read(n) for n in z.namelist()]

items = frames("Moon.zip")
assert items[6] == (root/"Moon-6.svg").read_bytes()
assert len(set(items)) == 13
if "--controller" in sys.argv:
    assert items == frames("Moon-advanced.zip")
checks = 0
samples = []
geometry = []
for f, raw in enumerate(items):
    tree = ET.fromstring(raw)
    assert tree.attrib["data-frame"] == str(f)
    assert tree.find(".//{*}mask") is not None
    assert not any(tree.findall(".//{*}"+k) for k in ["script","image","text","foreignObject"])
    assert b"HIDDEN_TEXT" not in raw and b"UNUSED" not in raw
    ids = [x.attrib["id"] for x in tree.iter() if "id" in x.attrib]
    assert len(ids)==len(set(ids))
    by_color = {p.get("fill"):p.get("d") for p in tree.findall(".//{*}path")}
    assert by_color["#FF6150"].count("C")>4
    assert by_color["#3BE08F"].count("C")>0
    assert by_color["#FFCD47"].count("Z")>1 and by_color["#46D5EF"].count("Z")==4
    geometry.extend(curves(f,by_color))
    actual = decode(raw)
    expected,safe = oracle(f)
    if f in (0,6,12):
        save_preview(actual,root/f"Moon-{f}.png")
    pixels = np.asarray(actual)
    bad = (np.abs(expected.astype(int)-pixels.astype(int)).max(axis=2)>3)&safe
    if bad.any():
        y,x = np.argwhere(bad)[0]
        raise AssertionError((f,int(bad.sum()),(x,y),expected[y,x],pixels[y,x]))
    assert safe.sum()>53500
    for color in [(255,97,80),(59,224,143),(255,205,71),(70,213,239),(32,57,99)]:
        assert ((pixels[:,:,:3] == color).all(axis=2)&safe).sum()>35, (f,color)
    samples.append(int(safe.sum()))
    checks += int(safe.sum())
print(f"PASS O07 actual SVG XML + Cairo: 13 distinct frames, matching still, {checks:,} independent ray/colour checks, {min(samples):,} minimum per frame; editable curves, cross-depth mask, fixed and variable strokes.")

print(f"PASS O07 editable geometry: {sum(n for n,_ in geometry):,} curve probes, largest absolute screen-space drift {max(err for _,err in geometry):.6f} px.")

# Use analytic paint coordinates, not the SVG's gradient transforms, source
# code's Jacobian or the app's brush sampler. Include all interior tile seams.
def painted_reference(frame,scale=1):
    x,y = rays(frame,scale)(10)
    image = np.zeros((*x.shape,4),float)
    safe = np.ones(x.shape,bool)
    counts = []
    def rect(a,b,w,h):
        return np.minimum.reduce([x-a,a+w-x,y-b,b+h-y])
    def ramp(edge,t,a,b):
        inside = edge>0
        p = np.clip(t[inside],0,1)[:,None]
        image[inside] = (1-p)*a+p*b
        safe[:] &= np.abs(edge)>2
        counts.append(int((edge>2).sum()))
    edge = rect(48,42,92,46)
    peak = 0.35+0.025*frame
    t = (x-48)/92
    ramp(edge,t/peak,[240,80,48,255],[64,208,144,255])
    second = (edge>0)&(t>peak)
    u = ((t[second]-peak)/(1-peak))[:,None]
    image[second]=(1-u)*[64,208,144,255]+u*[64,96,240,255]

    # Solve |(uv-focus) - t*(centre-focus)| = t*radius.
    edge = (1-np.hypot((x-210)/40,(y-65)/27))*27
    px,py = (x-170)/80-0.38,(y-38)/54-0.52
    b = px*0.12-py*0.02
    a = 0.48**2-0.12**2-0.02**2
    t = (np.sqrt(b*b+a*(px*px+py*py))-b)/a
    ramp(edge,t,[255]*4,[240,128,32,255])

    # Legacy angle ramps use a stroke-padded span to select the axis,
    # but actual painted coordinates come from the unpadded path.
    edge = rect(44+frame,115,92,46)
    angle = math.radians(32)
    ax = math.cos(angle)*math.hypot(96,50)/96
    ay = math.sin(angle)*math.hypot(96,50)/50
    t = 0.5+(((x-44-frame)/92-0.5)*ax+((y-115)/46-0.5)*ay)/(ax*ax+ay*ay)
    ramp(edge,t,[16,15,60,255],[154,144,253,255])
    safe &= np.abs(edge)>3
    # The stencil is a coloured ramp in the project. Only its alpha
    # multiplies the target. Cairo returns premultiplied channel values.
    ramp(rect(170,115,92,46),(x-170)/92,[0]*4,[238,136,34,255])
    return np.rint(image).astype(int),safe,counts

def inspect_paint(raw,f):
    document = ET.fromstring(raw)
    assert document.get("data-frame")==str(f)
    ids = [n.get("id") for n in document.iter() if "id" in n.attrib]
    assert len(ids)==len(set(ids))
    assert not any(document.findall(".//{*}"+k) for k in ["script","image","text","foreignObject"])
    assert document.find(".//{*}mask") is not None
    clips = document.findall(".//{*}clipPath")
    assert len(clips)==4 and all(c.find("{*}path") is not None for c in clips)
    assert any("C" in n.find("{*}path").get("d") for n in clips)
    gradients = document.findall(".//{*}linearGradient")+document.findall(".//{*}radialGradient")
    masters = {n.get("id"):n for n in gradients if n.findall("{*}stop")}
    assert sorted(len(n) for n in masters.values())==[2,2,2,3]
    assert sum(n.tag.endswith("radialGradient") for n in masters.values())==1
    moving = next(n for n in masters.values() if len(n)==3)
    assert abs(float(moving[1].get("offset"))-(.35+f*.025))<1e-7
    transforms = {}
    for n in gradients:
        if n.get("id") in masters:
            continue
        ref = n.get("{http://www.w3.org/1999/xlink}href","")
        assert ref.startswith("#") and masters[ref[1:]].tag==n.tag
        transform = n.get("gradientTransform")
        assert transform.startswith("matrix(") and n.get("gradientUnits")=="userSpaceOnUse"
        transforms[n.get("id")] = transform
    assert 4 < len(set(transforms.values())) <= 8192
    painted = [r.get("fill") for r in document.findall(".//{*}rect") if r.get("shape-rendering")=="crispEdges"]
    assert sorted(painted)==sorted(f"url(#{i})" for i in transforms)
    return len(transforms)

def inspect_edit():
    before = json.loads((root/"Prism-before.animuse").read_text())
    after = json.loads((root/"Prism.animuse").read_text())
    ribbon,light = [layer["art"]["shapes"][0] for layer in after["layers"][:2]]
    style = ribbon["paintStyle"]
    assert style["name"]=="晨光" and style["base"]==ribbon["gradient"]
    assert [k["time"] for k in style["keys"]]==[0,0.5]
    assert [k["gradient"]["stops"][1]["offset"] for k in style["keys"]]==[0.35,0.65]
    assert light["paintStyle"]["name"]=="琥珀" and light["gradient"]["radial"]
    assert light["gradient"]["end"]=={"x":0.38,"y":0.52} and light["gradient"]["radius"]==0.48
    # Undoing only those two overlays must reproduce the original exactly.
    for shape in [ribbon,light]:
        del shape["paintStyle"],shape["gradient"]
    assert before==after
    if "--controller" in sys.argv:
        receipt = json.loads((root/"Prism-receipt.json").read_text())
        assert receipt["tools"]==["paint_style","paint_key","paint_style"]
        assert receipt["state"]=="committed_in_document"
        assert receipt["providerVerified"] is False and receipt["fileWritten"] is False
        assert len((root/"Prism-review.txt").read_text().strip())>8
        assert "0.65:#40D090" in (root/"Prism-edit.txt").read_text()
    print("PASS O07 paint source: native before/after changes confined to two reversible overlays; exact moving stop, focal coordinates and unchanged path/scene IDs.")

inspect_edit()
paints = frames("Prism.zip")
assert paints[6]==(root/"Prism-6.svg").read_bytes() and len(set(paints))==13
if "--controller" in sys.argv:
    assert paints==frames("Prism-advanced.zip")
cells = []
inside = tested = maximum = 0
for f,raw in enumerate(paints):
    cells.append(inspect_paint(raw,f))
    expected,safe,counts = painted_reference(f)
    actual = decode(raw)
    if f in (0,6,12):
        save_preview(actual,root/f"Prism-{f}.png")
    pixels = np.asarray(actual)
    delta = np.abs(expected-pixels.astype(int)).max(axis=2)
    bad = (delta>3)&safe
    if bad.any():
        y,x = np.argwhere(bad)[0]
        raise AssertionError((f,int(bad.sum()),(x,y),expected[y,x],pixels[y,x],int(delta[safe].max())))
    assert min(counts)>1300 and safe.sum()>58000
    maximum = max(maximum,int(delta[safe].max()))
    tested += int(safe.sum())
    inside += int((safe&(expected[:,:,3]>0)).sum())
print(f"PASS O07 paint pixels: 13 SVGs + matching still; keyed 3-stop, radial focus, legacy angle and opacity stencil; {tested:,} ray checks ({inside:,} nonempty), maximum channel deviation {maximum}/255; {min(cells)}–{max(cells)} vector fields/frame.")
# A vector file should not be correct solely at native pixel centres.
# Fractional zoom also exposes hairline seams between adjacent fields.
zoomed = peak = 0
for f in (0,6,12):
    for scale in (1.375,2):
        expected,safe,_ = painted_reference(f,scale)
        actual = np.asarray(decode(paints[f],scale)).astype(int)
        delta = np.abs(expected-actual).max(axis=2)
        bad = (delta>3)&safe
        if bad.any():
            y,x = np.argwhere(bad)[0]
            raise AssertionError((scale,f,int(bad.sum()),(x,y),expected[y,x],actual[y,x],int(delta[safe].max())))
        peak = max(peak,int(delta[safe].max()))
        zoomed += int(safe.sum())
print(f"PASS O07 paint zoom: {zoomed:,} ray checks at 137.5% and 200%, including internal seams; maximum channel deviation {peak}/255.")

# Halo: a step cannot be bounded by a colour derivative. Independently test
# where the four physical discontinuities land, as well as decoded pixels.
def inspect_cuts():
    before = json.loads((root/"Halo-before.animuse").read_text())
    after = json.loads((root/"Halo.animuse").read_text())
    for index,name,count in [(0,"晨线",4),(1,"日环",7),(3,"半影",2)]:
        shape = after["layers"][index]["art"]["shapes"][0]
        style = shape.pop("paintStyle")
        assert style["name"] == name and style["base"] == shape["gradient"]
        assert len(style["base"]["stops"]) == count
        if index == 0:
            assert [k["time"] for k in style["keys"]] == [0,0.5]
            assert [[s["offset"] for s in k["gradient"]["stops"]] for k in style["keys"]] == [
                [0,.35,.35,1],[0,.65,.65,1]]
        if index == 1:
            assert [s["hex"] for s in style["base"]["stops"][1:4]] == ["#FFC060","#00FF00","#982068"]
            assert style["base"]["end"] == {"x":.38,"y":.52}
        prev = before["layers"][index]["art"]["shapes"][0]
        if "gradient" in prev:
            shape["gradient"] = prev["gradient"]
        else:
            del shape["gradient"]
    assert before == after
    if "--controller" in sys.argv:
        receipt = json.loads((root/"Halo-receipt.json").read_text())
        assert receipt["tools"] == ["paint_style","paint_edge","paint_style","paint_style"]
        assert receipt["state"] == "committed_in_document"
        assert receipt["providerVerified"] is False and receipt["fileWritten"] is False
        assert "渐变硬边键 光谱 0 晨线 色标1 到0.65 0.5秒" in (root/"Halo-edit.txt").read_text()
        assert len((root/"Halo-review.txt").read_text().strip())>8
    print("PASS O07 hard-stop source: paired animated stops, triple stop order and hidden alpha matte; exactly three shape overlays differ after reopen.")

def cut_curves(frame):
    t = .35 + .025*frame
    # Source lines and circular level sets in paint coordinates, not
    # inferred from the serialized SVG. Endpoints include unclipped edges.
    v = np.linspace(max(0,(t-.6)/.6),min(1,(t+.2)/.6),1025)
    uv = np.column_stack([(.2+t-.6*v)/.8,v])
    yield 4,[48,42],[92,46],uv,[[72,176,240,255],[255,152,48,255]]
    theta = np.linspace(0,2*np.pi,2049)
    for k,colors in [(.34,[[255,192,96,255],[152,32,104,255]]),
                     (.72,[[224,72,136,255],[36,56,96,255]])]:
        center = [.38+.12*k,.52-.02*k]
        uv = center + k*.48*np.column_stack([np.cos(theta),np.sin(theta)])
        yield 7,[170,38],[80,54],uv,colors
    uv = np.column_stack([np.full(1025,.5),np.linspace(0,1,1025)])
    levels = np.array([64,191])[:,None]*np.array([238,136,34,255])/255
    yield 2,[170,115],[92,46],uv,np.rint(levels).astype(int)

def cut_fields(raw,f):
    tree = ET.fromstring(raw)
    assert tree.get("data-frame")==str(f)
    assert tree.find(".//{*}mask") is not None
    assert not any(tree.findall(".//{*}"+k) for k in ["image","script","text","foreignObject"])
    assert len(tree.findall(".//{*}clipPath"))==4
    ids = [n.get("id") for n in tree.iter() if "id" in n.attrib]
    assert len(set(ids))==len(ids)
    masters,fields = {},{}
    for g in tree.findall(".//{*}linearGradient")+tree.findall(".//{*}radialGradient"):
        if len(g):
            masters[g.get("id")] = g
        else:
            ref = g.get("{http://www.w3.org/1999/xlink}href")
            assert ref.startswith("#") and masters[ref[1:]].tag==g.tag
            encoded = g.get("gradientTransform")
            assert encoded.startswith("matrix(") and encoded.endswith(")")
            a,b,c,d,x,y = map(float,encoded[7:-1].split())
            fields[g.get("id")] = (ref[1:],np.array([[a,c,x],[b,d,y],[0.,0.,1.]]))
    assert len(masters)==4 and 4<len(fields)<=8192
    peak = .35+.025*f
    expected = {4:[0,peak,peak,1],7:[0,.34,.34,.34,.72,.72,1],2:[.5,.5]}
    # Recover field ownership by actual rect/paint references. Do not rely
    # on output order or an application naming convention.
    regions = {n:[] for n in expected}
    for r in tree.findall(".//{*}rect"):
        if r.get("shape-rendering")!="crispEdges": continue
        ref = r.get("fill")
        assert ref.startswith("url(#") and ref.endswith(")")
        name,matrix = fields.pop(ref[5:-1])
        master = masters[name]
        offsets = [float(s.get("offset")) for s in master]
        n = len(offsets)
        if n==2 and offsets==[0,1]: continue   # legacy angle
        assert np.allclose(offsets,expected[n],atol=1e-9,rtol=0)
        if n==7:
            assert master.tag.endswith("radialGradient") and master[2].get("stop-color")=="#00FF00"
        # Resolve the serialized gradient's units independently. Scaling the
        # domain may not change the physical mapping or editable stop offsets.
        axis,span = {4:("x2",.9),7:("r",.48),2:("x2",1)}[n]
        units = float(master.get(axis))/span
        assert units in (1,64)
        matrix[:,:2] *= units
        x,y,w,h = [int(r.get(k)) for k in ("x","y","width","height")]
        assert w>0 and h>0
        regions[n].append((x,y,x+w,y+h,matrix))
    assert not fields
    worst = probes = 0
    contours = []
    for n,start,size,uv,colors in cut_curves(f):
        projected = ideal(f,10,start+uv*size)
        contours.append((projected,np.asarray(colors)))
        count = np.zeros(len(uv),int)
        for left,top,right,bottom,matrix in regions[n]:
            x,y = projected.T
            owned = (left<=x)&(x<right)&(top<=y)&(y<bottom)
            if not owned.any(): continue
            count[owned] += 1
            pts = projected[owned]
            # A field evaluated at the exact boundary should sample art
            # whose true pinhole projection is < 0.025 native pixels away.
            decoded = np.column_stack([pts,np.ones(len(pts))]) @ np.linalg.inv(matrix).T
            probe = ideal(f,10,start+decoded[:,:2]*size)
            worst = max(worst,float(np.linalg.norm(probe-pts,axis=1).max()))
        assert np.all(count==1) and worst <= .0250001,(f,n,worst)
        probes += len(uv)
    return probes,worst,contours

def cut_pixels(f,scale,raw,contours):
    base,safe,_ = painted_reference(f,scale)
    x,y = rays(f,scale)(10)
    def segment(mask,t,left,right):
        a = np.clip(t[mask],0,1)[:,None]
        base[mask] = np.rint((1-a)*left+a*right)
    t = .8*(x-48)/92+.6*(y-42)/46-.2
    peak = .35+.025*f
    inside = (x>48)&(x<140)&(y>42)&(y<88)
    segment(inside&(t<peak),t/peak,[24,40,88,255],[72,176,240,255])
    segment(inside&(t>=peak),(t-peak)/(1-peak),[255,152,48,255],[236,48,72,255])
    inside = np.hypot((x-210)/40,(y-65)/27)<1
    # Ray intersection with the final gradient circle: the inverse ratio
    # of chord lengths gives t even with the displaced focus.
    u,v = (x-170)/80-.38,(y-38)/54-.52
    length = np.hypot(u,v)
    dot = (.12*u-.02*v)/np.maximum(1e-15,length)
    t = length/(dot+np.sqrt(dot*dot+.48**2-.12**2-.02**2))
    segment(inside&(t<.34),t/.34,[255,250,212,255],[255,192,96,255])
    segment(inside&(t>=.34)&(t<.72),(t-.34)/.38,[152,32,104,255],[224,72,136,255])
    segment(inside&(t>=.72),(t-.72)/.28,[36,56,96,255],[16,32,56,255])
    inside = (x>170)&(x<262)&(y>115)&(y<161)
    base[inside] = np.rint(np.where(x[inside,None]<216,64,191)*[238,136,34,255]/255)
    bitmap = decode(raw,scale)
    if scale==1 and f in (0,6,12): save_preview(bitmap,root/f"Halo-{f}.png")
    actual = np.asarray(bitmap).astype(int)
    delta = np.abs(base-actual).max(axis=2)
    ys,xs = np.where(safe&(delta>3))
    assert len(xs)<200, (f,scale,len(xs))
    # Never waive an entire ring of pixels. A mismatched centre must be
    # close to a projective cut AND match one of its two limiting colours.
    # 0.025px geometry + 0.015px decoder precision. Includes internal seams.
    drift = 0.
    for row,col in zip(ys,xs):
        point = (np.array([col,row])+.5)/scale
        sample = actual[row,col]
        distance = float("inf")
        for line,colors in contours:
            if np.abs(colors-sample).max(axis=1).min()>3: continue
            seg = np.diff(line,axis=0)
            diff = point-line[:-1]
            r = np.clip(np.sum(diff*seg,axis=1)/np.sum(seg*seg,axis=1),0,1)
            distance = min(distance,np.linalg.norm(diff-r[:,None]*seg,axis=1).min())
        assert distance<=.04, (f,scale,col,row,sample,base[row,col],distance)
        drift = max(drift,float(distance))
    return int(safe.sum()),len(xs),drift

inspect_cuts()
halos = frames("Halo.zip")
assert len(set(halos))==13 and halos[6]==(root/"Halo-6.svg").read_bytes()
if "--controller" in sys.argv: assert halos==frames("Halo-advanced.zip")
total = probes = switched = geom = drift = 0
for f,raw in enumerate(halos):
    count,dev,contours = cut_fields(raw,f)
    probes += count
    geom = max(geom,dev)
    for scale in ([1,1.375,2] if f in (0,6,12) else [1]):
        n,changed,dist = cut_pixels(f,scale,raw,contours)
        total += n
        switched += changed
        drift = max(drift,dist)
print(f"PASS O07 hard-stop geometry: {probes:,} screen-space probes on moving line, eccentric rings and alpha cut; peak drift {geom:.6f}px.")
print(f"PASS O07 hard-stop pixels: 13 native SVGs + still, 100/137.5/200% Cairo, {total:,} tests; {total-switched:,} within 3/255, {switched} opposite-side samples within {drift:.6f}px of ideal cuts.")
