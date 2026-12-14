"""Exercise the application-exported HTML in Chromium, and independently
check 125 playback frames against measured colour/geometry and SVG files.
Only run on this suite's own trusted generated artifacts.
"""
from pathlib import Path
import io, os, shutil, sys
from PIL import Image, ImageDraw
from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1]).resolve()
names = ["linked","detached","radial","matte","ink"]
w,h = 256,128

def render_html(name):
    html = root/(name+".html")
    _,svg,data = render.extract(html)
    if name == "linked":
        for track in data["layers"]:
            assert len(track["pt"]) == 1 and len(track["gr"]) == 25
    return dict(render.frames(html,svg,w,h,1,range(25)))

def svg_pixels(name,frame):
    # Empty group gives the shared rasterizer an inert camera target. The
    # static SVG has already applied its transforms and contains no script.
    svg = (root/f"{name}-{frame}.svg").read_text().replace("</svg>",'<g id="cam"/></svg>')
    render.setup(svg,w,h)
    return render.frame("[0,{}]")[1]

def pixel(raw,x,y=64):
    i = (y*w+x)*4
    b,g,r,a = raw[i:i+4]
    return r,g,b,a

def check(images):
    for f in range(25):
        linked = images["linked"][f]
        value = 255*f/24
        for x in (64,192):
            r,g,b,a = pixel(linked,x)
            assert abs(r-value)<5 and g>=250 and abs(b-value)<5 and a == 255, (f,x,r,g,b,a)
        assert pixel(linked,8)[0]>249 and pixel(linked,119)[2]>249
        assert pixel(images["detached"][f],192)==pixel(linked,192)
        assert pixel(images["ink"][f],64)[1]>240
        disk = images["radial"][f]
        mask = images["matte"][f]
        assert disk[3::4] == mask[3::4], (f,"animated stencil alpha")
        assert pixel(disk,64)[3]>246
    for name in names:
        assert len(set(images[name].values()))==25, name
        for frame in [0,12,24]:
            expected = svg_pixels(name,frame)
            rendered = images[name][frame]
            largest = max(abs(x-y) for x,y in zip(expected,rendered))
            assert largest <= 1,(name,frame,largest)
    assert pixel(images["radial"][0],103)[3]==0
    assert pixel(images["radial"][24],103)[3]>120
    assert pixel(images["radial"][24],78)[0]>242
    assert pixel(images["detached"][24],17,35)[2]>240
    assert pixel(images["detached"][24],17,35)[1]<6
    print("PASS 125 HTML/JS pixel frames, 15 standalone SVG comparisons, alpha-preserving animated stencil, focus, radius, offset, orientation, linked and unlinked colours")

def browser_check():
    errors = []
    sheet = Image.new("RGB",(3*(w+8)+8,len(names)*(h+26)+8),"#10131D")
    draw = ImageDraw.Draw(sheet)
    with sync_playwright() as runner:
        browser = runner.chromium.launch(executable_path=os.environ.get("PAINT_BROWSER") or shutil.which("chromium"),
                                         headless=True,args=["--disable-gpu","--disable-dev-shm-usage"])
        page = browser.new_page(viewport={"width":w,"height":h}, offline=True)
        page.on("pageerror",lambda e:errors.append(str(e)))
        for n,name in enumerate(names):
            page.goto((root/(name+".html")).as_uri())
            actual = {}
            for col,f in enumerate((0,12,24,0)):
                page.evaluate("""f=>{
                   document.getElementById('play').style.display='none';
                   document.body.style.background='transparent';
                   document.documentElement.style.background='transparent';
                   window.Animuse.render(f);
                }""",f)
                im = Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA")
                if col==3:
                    assert im.tobytes()==actual[0].tobytes(),(name,"seek reset")
                    continue
                actual[f] = im
                left,top = 8+col*(w+8),8+n*(h+26)
                sheet.paste(im,(left,top),im)
                draw.text((left+2,top+h+4),f"{name}    F{f:02d}",fill="#CBD4F6")
            if name in ("linked","ink"):
                for f,im in actual.items():
                    r,g,b,a = im.getpixel((64,64))
                    assert min(a,g)>241 and abs(r-255*f/24)<7 and abs(b-255*f/24)<7, (name,f,r,g,b,a)
            if name == "detached":
                r,g,b,a = actual[24].getpixel((17,35))
                assert min(r,b,a)>235 and g<12
            if name in ("radial","matte"):
                assert actual[0].getpixel((103,64))[3] < 2
                assert actual[24].getpixel((103,64))[3] > 120
        browser.close()
    assert not errors,errors
    sheet.save(root/"Chromium-Paint.png")
    print("PASS offline Chromium: 5 HTML exports, 15 measured screenshots + 5 deterministic rewinds, no page errors")

if __name__ == "__main__":
    check({name:render_html(name) for name in names})
    browser_check()
