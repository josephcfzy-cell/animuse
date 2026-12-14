"""Sample only the local pages and stand-alone SVGs just emitted by our test."""
import io
from pathlib import Path
import os
import shutil
import sys
from PIL import Image, ImageChops
from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1]).resolve()
width, height = 740, 360
centers = [(86 + i * 142, y) for i, y in enumerate([143, 94, 155, 102, 159])]
stages = ["Dawn", "Jade", "Override", "Boil", "Frozen"]


def check(im, stage, frame):
    for i, (x, y) in enumerate(centers):
        # A point on the unobscured centerline, clear of every decoration.
        y -= round((i + 1) * 3 * frame / 24)
        ideal = (248,165,80) if stage == "Dawn" else (87,219,204)
        if stage == "Override" and i == 1:
            ideal = (238,100,82)
        actual = im.getpixel((x,y))[:3]
        assert actual == ideal, (stage,frame,i,actual,ideal)
        if frame == 0 and stage not in ("Boil", "Frozen"):
            # The rightmost point is 47 px from the center. The linked
            # line at 9 px covers three more external pixels than the old one.
            line = im.getpixel((x+47,y-5))[:3]
            distant = im.getpixel((x+50,y-5))[:3]
            narrow = stage == "Dawn" or (i == 3 and stage == "Override")
            pen = (164,71,67) if narrow else (18,92,120)
            assert max(abs(a-b) for a,b in zip(line,pen)) <= 6, (stage,i,line,pen)
            assert (distant == pen) == (not narrow), (stage,i,distant,pen)


def svg(stage,frame):
    source = (root / (stage+"-"+str(frame)+".svg")).read_text().replace("</svg>", '<g id="cam"/></svg>')
    render.setup(source,width,height)
    raw = render.frame("[0,{}]")[1]
    return Image.frombytes("RGBA",(width,height),raw,"raw","BGRA")


def run():
    with sync_playwright() as runner:
        browser = runner.chromium.launch(executable_path=os.environ.get("PAINT_BROWSER") or shutil.which("chromium"),
                                          headless=True,args=["--disable-gpu","--disable-dev-shm-usage"])
        page = browser.new_page(viewport={"width":width,"height":height},offline=True)
        errors = []
        page.on("pageerror",lambda exc:errors.append(str(exc)))
        images = {}
        markup = {}
        for stage in stages:
            page.goto((root / (stage+".html")).as_uri())
            for frame in (0,12,24,0):
                page.evaluate("""f=>{
                    window.Animuse.pause();document.getElementById('play').style.display='none';
                    window.Animuse.render(f);
                }""",frame)
                shot = Image.open(io.BytesIO(page.screenshot())).convert("RGB")
                check(shot,stage,frame)
                rendered = page.evaluate("document.querySelector('svg').outerHTML")
                if (stage,frame) in images:
                    # Chromium's changed tile boundaries after seeking can
                    # slightly alter edge antialiasing. Require byte-identical
                    # SVG and a bounded residual (average absolute RGB error).
                    assert rendered == markup[(stage,frame)], (stage, "rewind markup")
                    diff = ImageChops.difference(shot, images[(stage,frame)])
                    mae = sum(diff.tobytes()) / (width*height*3)
                    assert mae < 0.03, (stage, "rewind pixel MAE", mae)
                else:
                    markup[(stage,frame)] = rendered
                    images[(stage,frame)] = shot
                    check(svg(stage,frame),stage,frame)
                    shot.save(root / f"{stage}-{frame}.png")
        browser.close()
        assert not errors, errors
        for frame in (0,12,24):
            # Compare both vector programs and an independent rasterizer
            # byte-for-byte. Chromium can retile between page loads.
            assert markup["Boil",frame] == markup["Frozen",frame]
            assert svg("Boil",frame).tobytes() == svg("Frozen",frame).tobytes()
            diff = ImageChops.difference(images["Boil",frame],images["Frozen",frame])
            assert sum(diff.tobytes()) / (width*height*3) < 0.03
            assert images["Boil",frame].tobytes() != images["Jade",frame].tobytes()
        print("PASS D20 · 15 offline Chromium + 15 independent SVG frames, 5 SVG-exact rewinds (RGB MAE <0.03), five animated canopies, external stroke width, local color/width exceptions and SVG/Cairo pixel-identical freeze")


if __name__ == "__main__":
    run()
