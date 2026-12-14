#!/usr/bin/env python3
"""Read real exported paths in an offline browser; no replacement drawing."""
from pathlib import Path
import os
import sys
import io
from PIL import Image, ImageChops
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1]).resolve()
groups = (
    ("Ribbon", (320,240), ("Original","Rest","Tween","Match","Exit","Edit")),
    ("Cage", (300,180), ("Before","Push","Reverse")),
    ("Moon", (768,432), ("Rest","Half","Peak","Sweep","Reverse","Reedit")),
)
frames = {}
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.getenv("CHROMIUM_BINARY"), args=["--no-sandbox"])
    for project, (w,h), frameset in groups:
        page = browser.new_page(viewport={"width":w,"height":h}, offline=True)
        for name in frameset:
            stem = f"{project}-{name}"
            page.goto((root/f"{stem}.svg").as_uri())
            assert page.locator("svg path").count() >= 2, stem
            page.screenshot(path=root/f"{stem}.png", animations="disabled")
            image = Image.open(root/f"{stem}.png").convert("RGB")
            assert image.size == (w,h)
            frames[stem] = image
        page.close()
    player = browser.new_page(viewport={"width":320,"height":240}, offline=True)
    errors = []
    player.on("pageerror", lambda e: errors.append(str(e)))
    player.goto((root/"Ribbon.html").as_uri())
    # Hide only the exported player overlay, never alter paths or transforms.
    player.add_style_tag(content="#play { visibility:hidden !important }")
    silhouettes = set()
    fps = player.evaluate("window.Animuse.data.fps")
    times = {0:"Rest",round(0.5*fps):"Tween",fps:"Match",2*fps:"Exit"}
    for n in range(2*fps+1):
        player.evaluate("n => window.Animuse.render(n)", n)
        image = Image.open(io.BytesIO(player.screenshot(animations="disabled"))).convert("RGB")
        silhouettes.add(image.crop((0,0,320,158)).tobytes())
        if n in times:
            expected = frames["Ribbon-"+times[n]]
            delta = ImageChops.difference(image,expected)
            mismatches = sum(max(p)>16 for p in delta.getdata())
            assert mismatches < 30, (n,mismatches)
        assert any(image.getpixel((120,y)) == (230,104,68) for y in range(177,220)), ("torn join",n)
    assert not errors, errors
    assert len(silhouettes) > 28, len(silhouettes)
    print("PASS HTML player:",2*fps+1,"frames, distinct silhouettes",len(silhouettes),", 4 SVG comparisons")
    player.close()
    browser.close()

def diff(a,b):
    return ImageChops.difference(frames[a],frames[b])
def changed(a,b):
    d = diff(a,b)
    box = d.getbbox()
    count = sum(p != (0,0,0) for p in d.getdata())
    print(f"{a} -> {b}: {count} pixels, bounds {box}")
    return count,box

n,_ = changed("Cage-Before","Cage-Push")
assert n > 300
assert frames["Cage-Before"].getpixel((154,90)) == (255,208,129)
assert frames["Cage-Push"].getpixel((196,75)) == (255,208,129)
assert frames["Cage-Push"].getpixel((154,90)) == (52,114,106)
assert changed("Cage-Before","Cage-Reverse")[0] == 0
assert frames["Moon-Rest"].getpixel((541,196)) == (16,38,56)
for left,right in (("Rest","Half"),("Half","Peak"),("Peak","Sweep"),("Sweep","Reedit")):
    n,box = changed(f"Moon-{left}",f"Moon-{right}")
    assert n > 150 and box and 60 < box[0] and box[2] < 365
assert changed("Moon-Rest","Moon-Reverse")[0] == 0
print("PASS Offline Chromium: intermediate curvature, push, recovered pixels, live reopened handle and cage")

# Authoritative shapes are the actual re-opened package exported by Animuse.
# Green-lighting a screenshot of a standalone demo path would miss a preview
# that fails to save, a visible template, or a seam that tears on re-edit.
navy, gold, vermilion = (16,38,56), (255,200,117), (230,104,68)
assert frames["Ribbon-Original"].getpixel((120,182)) == navy
assert frames["Ribbon-Rest"].getpixel((120,182)) == vermilion
assert frames["Ribbon-Rest"].getpixel((142,25)) == navy
assert frames["Ribbon-Match"].getpixel((142,25)) == gold
assert frames["Ribbon-Exit"].getpixel((142,25)) == navy
assert frames["Ribbon-Edit"].getpixel((120,163)) == vermilion
assert frames["Ribbon-Match"].getpixel((120,163)) != vermilion
assert frames["Ribbon-Exit"].getpixel((120,214)) == vermilion
for name in ("Rest","Tween","Match","Edit","Exit"):
    frame = frames["Ribbon-"+name]
    assert (204,34,170) not in set(frame.getdata()), "reference must stay hidden"
    assert frame.getpixel((112,93)) == gold
    # Every column between the original endpoints must still hit ink: no
    # separation of the joined halves after reloading and moving the knot.
    for x in range(38,222):
        assert any(frame.getpixel((x,y)) == vermilion for y in range(145,224)), (name,x)
assert diff("Ribbon-Original","Ribbon-Rest").crop((0,0,320,160)).getbbox() is None
assert diff("Ribbon-Exit","Ribbon-Rest").crop((0,0,320,160)).getbbox() is None
for a,b in (("Original","Rest"),("Rest","Tween"),("Tween","Match"),("Match","Exit"),("Match","Edit")):
    count,box = changed("Ribbon-"+a,"Ribbon-"+b)
    assert count > (25 if a=="Original" else 250), (a,b,count)
    if b=="Edit": assert box[1] >= 158
print("PASS Ribbon: hidden stencil, re-opened morph, continuous animated weld and live knot re-edit")
