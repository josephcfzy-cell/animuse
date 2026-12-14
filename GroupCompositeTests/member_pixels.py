"""Pixel oracle for the public MaskStage fixture, and (optional) a StudioChat commit.
The formulas below are independent of Animuse's own mask math. No device claims."""
from pathlib import Path
import json, io, sys, os
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render

root = Path(sys.argv[1]).resolve()
spec = {"member-hide":[0,6,12],"member-moved":[0],"member-reveal":[0],"member-visible":[0],"member-stack":[0]}
if "--controller" in sys.argv:
    spec = {"Window":[0,6,12],"Added":[0,6,12]}
    assert (root/"Window.animuse-pack").is_file()
    assert "group_mask_members" in (root/"Window.receipt.json").read_text()
    assert "霞光:接收" in (root/"Window.txt").read_text()
clear = (0,0,0,0)
checks = 0

def expected(name, f, x, y):
    if name in ("Window","Added"):
        if y < 8: return 255,166,82,255
        if 8 + f*4//3 <= x < 108 + f*4//3 and not 36 <= x < 60:
            if name == "Added" and 54 <= y < 66: return 36,168,111,255
            return 223,53,76,255
        return clear
    if name == "member-visible":
        if y >= 16 and y < 80: return None
        if y >= 80: return 255,255,0,255
        return (255,255,255,255) if 8 <= x < 88 or 124 <= x < 156 else clear
    if y >= 80: return 255,255,0,255
    if name == "member-stack":
        return (128,0,0,128) if 16 <= y < 32 and 48 <= x < 124 else clear
    white = name == "member-reveal"
    a = white or 8 + f*4//3 <= x < 88 + f*4//3
    if y < 16: return (255,0,255,255) if white else clear
    if y < 32:
        return (255,0,0,255) if a and name != "member-moved" else clear
    g = 128 if 32 <= x < 56 else 255
    if y < 48: return (0,g,0,g) if a else clear
    if y < 64:
        if not 48 <= x < 124: return clear
        if x >= 110: return 0,0,255,255
        return (0,0,g,g) if a else clear
    if white: return clear  # later child was added only to the hide/moved fixtures
    return (255,0,255,255) if 124 <= x < 156 else clear

def verify(kind, frame, image, implementation):
    global checks
    assert image.size == (160,96)
    for y in range(96):
        for x in range(160):
            exp = expected(kind,frame,x,y)
            if exp is None: continue
            pixel = image.getpixel((x,y))
            if implementation == "Chromium":
                pixel = tuple(round(c*pixel[3]/255) for c in pixel[:3]) + (pixel[3],)
            assert all(abs(a-b) <= 3 for a,b in zip(pixel,exp)), (kind,frame,x,y,implementation,pixel,exp)
            checks += 1

for kind, frames in spec.items():
    html = root/(kind+".html")
    _,svg,data = render.extract(html)
    w,h = data["w"],data["h"]
    actual = []
    for frame,pixels in render.frames(html,svg,w,h,1,frames):
        actual.append(frame)
        text = (root/f"{kind}-{frame}.svg").read_text().replace("<defs>",'<g id="cam"/><defs>',1)
        render.setup(text,w,h)
        _,still = render.frame(json.dumps([frame,{}]))
        for label,buf in [("JS player",pixels),("static SVG",still)]:
            img = Image.frombytes("RGBA",(w,h),buf,"raw","BGRA")
            verify(kind,frame,img,label)
        assert pixels == still, (kind,frame,"SVG disagrees with player")
    assert actual == frames
print("PASS member mask",checks,"analytic premultiplied RGBA pixel checks, JS runtime and independent SVG",list(spec))
if os.getenv("GROUP_BROWSER"):
    from playwright.sync_api import sync_playwright
    checks = 0
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.environ["GROUP_BROWSER"],headless=True,
                                     args=["--disable-gpu","--disable-dev-shm-usage"])
        page = browser.new_page(offline=True,viewport={"width":160,"height":96})
        errors = []
        page.on("pageerror",lambda error: errors.append(str(error)))
        for kind, frames in spec.items():
            page.goto((root/(kind+".html")).as_uri())
            page.add_style_tag(content="html,body{background:transparent!important}button{display:none!important}")
            for frame in frames:
                page.evaluate("f => window.Animuse.render(f)",frame)
                img = Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA")
                verify(kind,frame,img,"Chromium")
                img.save(root/f"{kind}-{frame}-browser.png")
        assert not errors,errors
        print("PASS member mask",checks,"independent offline Chromium",browser.version,"RGBA checks")
        browser.close()
