"""Optional Chromium smoke test against the exact exported offline files."""
import io, os, sys
from pathlib import Path
from PIL import Image
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1]).resolve()
red, blue, green = (255,0,0,255),(0,0,255,255),(0,255,0,255)
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("CHROME"),headless=True)
    page = browser.new_page(viewport={"width":128,"height":96})
    page.on("pageerror",lambda message: sys.exit(f"Browser error: {message}"))
    page.route("http://**/*",lambda route:route.abort())
    page.route("https://**/*",lambda route:route.abort())
    for name in ["HeldOrder","LiquidPulse","StrokeClip","StrokeCut","StrokeBase","Silhouette","StrokeCurve"]:
        page.goto((root / (name + ".html")).as_uri())
        page.add_style_tag(content="html,body{background:transparent!important}#play{display:none!important}")
        data={}
        for f in (24,0,12,11,29,12):
            page.evaluate("(f)=>window.Animuse.render(f)",f)
            png=page.screenshot(omit_background=True)
            img=Image.open(io.BytesIO(png)).convert("RGBA")
            if f in data: assert img.tobytes() == data[f].tobytes()
            data[f]=img
            if f in [0,12,24]: (root/(name+"-"+str(f)+".png")).write_bytes(png)
        def pixel(f,x=60,y=48): return data[f].getpixel((x,y))
        if name=="HeldOrder":
            for f in data: assert pixel(f) == (green if 12<=f<24 else blue) and pixel(f,90)==blue, (name,f,pixel(f))
        elif name=="LiquidPulse":
            assert pixel(0,64)[3]==0 and pixel(24,64)[3]==255
        elif name in ["StrokeClip","StrokeCut"]:
            for f in (0,12,24):
                alpha=[pixel(f,x)[3] for x in (30,62,90)]
                assert pixel(f,8)[3]==pixel(f,118)[3]==0 and pixel(f,62)==red
                if name=="StrokeCut": assert alpha=={0:[255,255,255],12:[0,255,255],24:[0,255,0]}[f]
                else: assert [pixel(f,x) for x in (30,90)] == {0:[red,red],12:[blue,red],24:[blue,blue]}[f]
        elif name=="StrokeBase":
            assert pixel(0,12)[3]==pixel(0,88)[3]==0 and pixel(0,40)==blue
        elif name=="Silhouette":
            assert pixel(0,10)==red and pixel(24,10)==green and pixel(0,112)[3]==0 and pixel(12,112)==green
            for f in data: assert pixel(f,45)==green and pixel(f,76)[3]==0
        elif name=="StrokeCurve":
            assert any(pixel(0,35,y)==blue for y in range(12,64))
            assert all(pixel(0,90,y)==red for y in range(12,84))
        print("PASS",browser.version,name,"24→0→12→11→29→12")
    browser.close()
