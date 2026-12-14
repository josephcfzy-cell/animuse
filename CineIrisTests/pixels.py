"""Decode the real exported iris. Compare moments with an independent geometric-optics model.
Optional IRIS_BROWSER=/path/to/chromium adds native HTML/CSS and projected-view coverage.
The diagnostic writer only saves untouched pixels returned by Animuse's runtime or Chromium.
"""
import io, json, math, os, sys, subprocess
from pathlib import Path
import numpy as np
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render

root=Path(sys.argv[1]).resolve()
w,h=384,216
frames=[0,12,24]
cases={"Gaussian": (0,1,0), "Disc":(0,1,0), "Wide":(0,2,0), "Upright":(0,2,90),
       "Diagonal":(6,2,45), "Triangle":(3,1,0), "TriangleFlip":(3,1,180)}
samples=[]
def measure(image,label,frame,host):
    values=np.array(image.getchannel("A"),dtype=np.float64)/255
    y,x=np.mgrid[0:h,0:w]; x=x+0.5;y=y+0.5
    if label=="Projective":
        spots=[(192.0,20)]
    else: spots=[(96.0,2),(288.0,20)]
    for centre,z in spots:
        a=values*(abs(x-centre)<90)
        m=a.sum()
        assert m>0,(host,label,frame,z,"empty")
        cx,cy=np.sum(a*x)/m,np.sum(a*y)/m
        dx=x-cx;dy=y-cy
        xx,yy,xy=[np.sum(a*f)/m for f in (dx*dx,dy*dy,dx*dy)]
        skew=np.sum(a*dx**3)/m/max(1,xx**1.5)
        inside=np.sum(a*(np.hypot(dx,dy)<14))/m
        row=dict(host=host,label=label,frame=frame,z=z,mass=m,cx=cx,cy=cy,xx=xx,yy=yy,xy=xy,skew=skew,inner=inside)
        samples.append(row)
        print("%-11s %-13s F%02d z=%2d area=%6.1f offset=%5.2f,%5.2f cov=%6.1f,%6.1f,%6.1f skew=%5.2f inner=%.3f"%(host,label,frame,z,m,cx-centre,cy-108,xx,yy,xy,skew,inside),flush=True)
def svg_image(raw):
    return Image.frombytes("RGBA",(w,h),raw,"raw","BGRA")
for label in cases:
    path=root/(label+".html")
    _,svg,data=render.extract(path)
    rows=subprocess.check_output(["node",str(render.HERE/"frames.cjs"),str(path),*map(str,frames)]).splitlines()
    assert len(rows)==len(frames)
    for row in rows:
        render.setup(svg,w,h)
        f,raw=render.frame(row)
        still=(root/f"{label}-{f}.svg").read_text().replace("<defs>",'<g id="cam"/><defs>',1)
        render.setup(still,w,h)
        _,offline=render.frame(json.dumps([f,{}]))
        for host,pixels in [("Node",raw),("SVG",offline)]:
            image=svg_image(pixels)
            measure(image,label,f,host)
            if host=="SVG" and f in (0,24): image.save(root/f"{label}-{f}-svg.png")
if os.environ.get("IRIS_BROWSER"):
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.environ["IRIS_BROWSER"], headless=True,
                                   args=["--disable-gpu","--disable-dev-shm-usage"])
        page=browser.new_page(offline=True,viewport={"width":w,"height":h})
        errors=[]
        page.on("pageerror",lambda e:errors.append(str(e)))
        for label in [*cases,"Projective"]:
            page.goto((root/(label+".html")).as_uri())
            page.add_style_tag(content="html,body{background:transparent!important}button{display:none!important}")
            for f in frames:
                page.evaluate("f=>window.Animuse.render(f)",f)
                image=Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA")
                measure(image,label,f,"Chromium")
                if f in (0,24): image.save(root/f"{label}-{f}-browser.png")
        assert not errors,errors
        print("Chromium",browser.version)
        browser.close()
(root/"measurements.json").write_text(json.dumps(samples,indent=2))

# Independent central moments of a uniformly filled aperture, convolved
# with the original 16×16 square. Do not read the generated kernel or sigma.
def verify(rows):
    errors=[]
    by_id={}
    for r in rows:
        f,z,key=r["frame"],r["z"],r["label"]
        by_id[r["host"],key,f,z]=r
        assert abs(r["mass"]-256)<13,r
        centre=192 if key=="Projective" else (96 if z==2 else 288)
        assert abs(r["cx"]-centre)<0.25 and abs(r["cy"]-108)<0.25,r
        if key=="Gaussian": continue
        blades,ratio,angle=(0,2,0) if key=="Projective" else cases[key]
        object_mm,focus_mm=z*1000,(2+18*f/24)*1000
        radius=150**2*abs(object_mm-focus_mm)/(2*object_mm*(focus_mm-150))*384/(36*2)
        e=(0.25 if blades==0 else (2+math.cos(2*math.pi/blades))/12)*radius**2
        c=math.cos(math.radians(angle));s=math.sin(math.radians(angle))
        vx=(16**2-1)/12+e*(ratio*c*c+s*s/ratio)
        vy=(16**2-1)/12+e*(ratio*s*s+c*c/ratio)
        cov=e*(ratio-1/ratio)*c*s
        error=max(abs(r['xx']/vx-1),abs(r['yy']/vy-1))
        errors.append(error)
        assert error<0.085 and abs(r["xy"]-cov)<10,(r,vx,vy,cov)
        if key in ("Triangle","TriangleFlip") and radius>15:
            sign=(1 if key=="Triangle" else -1)*(1 if object_mm>focus_mm else -1)
            assert sign*r['skew']>0.26,r
    for host in {r["host"] for r in rows}:
        disc=by_id[host,"Disc",0,20]
        gaussian=by_id[host,"Gaussian",0,20]
        assert gaussian["inner"]-disc["inner"]>0.08,(host,gaussian,disc)
        assert by_id[host,"Wide",0,20]["xx"] > 3*by_id[host,"Upright",0,20]["xx"]
        assert by_id[host,"Wide",24,2]["yy"] < by_id[host,"Upright",24,2]["yy"]/3
    print("PASS",len(rows),"decoded light measurements; max per-axis second-moment error %.3f%%;"%(100*max(errors)),
          "finite pupil vs Gaussian, anamorphic rotation, front/back odd blade sign, neutral energy and centroid.")
verify(samples)
# Isolate aperture automation from the rack: hold focus at 2 m and let
# the f-number vary 2 -> 5 -> 8. The aperture response must follow 1/N².
path=root/"AperturePull.html"
_,svg,data=render.extract(path)
rows=subprocess.check_output(["node",str(render.HERE/"frames.cjs"),str(path),*map(str,frames)]).splitlines()
a=[]
for row in rows:
    render.setup(svg,w,h)
    f,raw=render.frame(row)
    measure(svg_image(raw),"AperturePull",f,"Node")
    a.append(samples[-1]["xx"]-21.25)
assert all(abs(x/a[0]-expected)<0.045 for x,expected in zip(a,[1,0.16,0.0625])),a
print("PASS f/2, f/5, f/8 constant-focus aperture pull: horizontal light variances above source",a)

path=root/"Lantern-Tide.html"
_,svg,data=render.extract(path)
w,h=data["w"],data["h"]
indices=[0,12,24,36,48,60,72,84,95]
rows=subprocess.check_output(["node",str(render.HERE/"frames.cjs"),str(path),*map(str,indices)]).splitlines()
results=[]
for row in rows:
    render.setup(svg,w,h)
    f,raw=render.frame(row)
    image=svg_image(raw)
    results.append(raw)
    if f in (0,24,48): image.save(root/f"Lantern-Tide-{f}.png")
assert len(set(results))==len(indices)
print("PASS Lantern Tide: 9 distinct full-document samples")
(root / "aperture-measurements.json").write_text(json.dumps(
    [row for row in samples if row["label"]=="AperturePull"],indent=2))
if os.environ.get("IRIS_BROWSER"):
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.environ["IRIS_BROWSER"], headless=True,
                                    args=["--disable-gpu","--disable-dev-shm-usage"])
        page=browser.new_page(offline=True,viewport={"width":w,"height":h})
        errors=[]
        page.on("pageerror",lambda e:errors.append(str(e)))
        page.goto(path.as_uri())
        page.add_style_tag(content="button{display:none!important}")
        captures=set()
        for f in [0,24,48]:
            page.evaluate("f=>window.Animuse.render(f)",f)
            captures.add(page.screenshot(path=str(root/f"Lantern-Tide-{f}-browser.png")))
        assert not errors and len(captures)==3,errors
        browser.close()
        print("PASS Lantern Tide: 3 distinct offline Chromium captures")
