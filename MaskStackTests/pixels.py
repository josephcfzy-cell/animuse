"""Run the real exported animation script and compare independent coverage math.
Optional MASK_BROWSER=/path/to/chromium adds real browser screenshots, not JS mocks."""
import io
import json
import os
from pathlib import Path
import sys

from PIL import Image, ImageChops

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1]).resolve()
samples = dict(stack=[0,6,12], legacy=[0,12], inverted=[0,12], subtract=[0,12],
               nested=[0,12], eight=[0], expanded=[0,6,12], expandedZoom=[0,6,12],
               expandedFraction=[0,6,12], expandedTriple=[0,6,12],
               expandedInvert=[0,6,12], expandedPNG=[0,6,12], expandedGroup=[0,6,12],
               blend=[0], Eclipse=[0,18,36])
reference = {}
opaque = [(196,82,132),(42,45,100),(208,178,226),(250,223,255),(54,82,132),
          (196,141,194),(83,100,196),(162,91,196),(88,118,195),(234,208,255),
          (0,0,137),(142,59,62),(167,132,125),(212,72,133),(66,137,181),
          (195,81,131),(55,142,195)]


def coverage(kind, frame, x, y):
    t = frame / 24.0
    u = x - int(32*t)
    a = ((1 if u < 40 else 128/255) * (1 - t)) if 0 <= u < 80 and y < 64 else 0
    if kind == 'expandedPNG':
        return ((1 if u < 41 else 128/255) * (1-t)) if -1 <= u < 81 and y < 65 else 0
    if kind.startswith('expanded'):
        scale = {'expandedZoom':2,'expandedFraction':1.5,'expandedTriple':3}.get(kind,1)
        mid = 80 + int(16*t) * scale
        covered = int(mid-20*scale-1 <= x < mid+20*scale+1 and 48-18*scale-1 <= y < 48+18*scale+1)
        return 0.5*(1-covered) if kind == 'expandedInvert' else covered
    if kind == 'legacy': return a
    if kind == 'eight': return int(x % 20 < 16)
    if kind == 'subtract': return 1 - 0.5*a
    if kind == 'inverted': return 0.6 * (1-a)
    if kind == 'nested': return a if 72 <= x < 144 else 0
    if 72 <= x < 144: a = 0.75 + 0.25*a
    if 24 <= x - int(t*48) < 56 or 110 <= x < 130: a = 0
    return 0.8 * a


def check(kind, f, image, browser=False):
    if kind == "Eclipse":
        # Independent visibility checks for the moving silhouette.
        assert image.getpixel((320,90))[0] < 170
        return
    if kind == "blend":
        for slot, target in enumerate(opaque):
            if slot == 3 and not browser:
                # librsvg 2.54 does not implement CSS plus-lighter.
                continue
            for y, want in ((10,tuple((b+s)/2 for b,s in zip((54,141,194),target))),
                            (30,target),(50,opaque[0])):
                if slot == 3 and y == 10: want = (152,182,255)
                actual = image.getpixel((20*slot+10,y))
                assert actual[3] == 255
                assert max(abs(v-w) for v,w in zip(actual,want)) <= 3, (kind,slot,y,actual,want)
        return
    for y in range(96):
        for x in range(160):
            want = round(255*coverage(kind,f,x,y))
            a = image.getpixel((x,y))[3]
            assert abs(a-want) <= 2, (kind,f,x,y,a,want)


for kind, frames in samples.items():
    html = root/(kind+'.html')
    _, svg, data = render.extract(html)
    w,h = data['w'], data['h']
    for f, pixels in render.frames(html, svg, w, h, 1, frames):
        still = (root/f"{kind}-{f}.svg").read_text().replace("<defs>",'<g id="cam"/><defs>',1)
        render.setup(still,w,h)
        _, offline = render.frame(json.dumps([f,{}]))
        for raw in (pixels,offline):
            image = Image.frombytes("RGBA",(w,h),raw,"raw","BGRA")
            check(kind,f,image)
        if kind != "Eclipse": assert offline == pixels, (kind,f)
        if kind == "Eclipse": image.save(root/f"Eclipse-{f}.png")
        reference[kind,f] = image
assert len({reference["Eclipse",i].tobytes() for i in samples["Eclipse"]}) == 3
print("PASS Node/librsvg + standalone SVG: 33 matte frames pixel-identical; 506880 alpha samples per path, 16 blend modes + animated Eclipse. CSS plus-lighter needs Chromium.")

if os.environ.get("MASK_BROWSER"):
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.environ["MASK_BROWSER"],headless=True,
                                     args=["--disable-gpu","--disable-dev-shm-usage"])
        page = browser.new_page(offline=True)
        errors = []
        page.on("pageerror", lambda err: errors.append(str(err)))
        for kind,frames in samples.items():
            w,h = reference[kind,0].size
            page.set_viewport_size(dict(width=w,height=h))
            page.goto((root/(kind+".html")).as_uri())
            page.add_style_tag(content="html,body{background:transparent!important}button{display:none!important}")
            for f in frames:
                page.evaluate("f => window.Animuse.render(f)",f)
                image = Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA")
                check(kind,f,image,True)
                if kind not in ("blend","Eclipse"):
                    diff = ImageChops.difference(image.getchannel('A'),reference[kind,f].getchannel('A'))
                    assert diff.getextrema()[1] <= 2, (kind,f)
                if kind == "Eclipse": image.save(root/f"Eclipse-{f}-browser.png")
        assert not errors, errors
        print("PASS",browser.version,"offline HTML: 506880 alpha samples, 17 blend modes × 3 coverage cases + Eclipse")
        browser.close()
