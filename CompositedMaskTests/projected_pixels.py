"""Cross-depth nested Alpha, against independent camera rays and straight Alpha."""
import io
import math
import os
from pathlib import Path
import shutil
import sys

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(sys.argv[1]).resolve()
W, H = 160, 96
UNITS = 20 * math.tan(math.pi / 6) / W
FOCAL = W / (2 * math.tan(math.pi / 6))


def screen_to_sheet(x, y, f, distance, pinhole):
    cx, cy, zoom = 80 + 7 * f / 12, 48, 1.1 + 0.12 * f / 12
    x, y = (x - W / 2) / zoom, (y - H / 2) / zoom
    if not pinhole:
        gain = 1 + 0.95 * (10 / distance - 1)
        return cx + x / gain, cy + y / gain
    # Camera rays with optical yaw and an untranslated (zero-dolly) eye.
    a = math.radians(-4 + 16 * f / 12)
    dx = math.sin(a) + (x / FOCAL) * math.cos(a)
    dz = math.cos(a) - (x / FOCAL) * math.sin(a)
    return cx + distance * dx / (UNITS * dz), cy + distance * (y / FOCAL) / (UNITS * dz)


def expected(x, y, f, pinhole):
    def hit(depth, x1,y1,x2,y2):
        dx,dy = screen_to_sheet(x,y,f,depth,pinhole)
        return x1 <= dx < x2 and y1 <= dy < y2
    translate = 8 * f / 12
    a1 = 0.6 * hit(8,34+translate,27,84+translate,75)
    a2 = 0.4 * hit(14,54,31,112,74)
    alpha = (1-(1-a1)*(1-a2)) * 0.5 * 0.8 * hit(12,47,19,117,80)
    alpha *= 0.9 * hit(12,35,20,120,88)
    alpha *= 0.8 * 0.75 * hit(13,48,28,121,78)
    alpha *= 0.9 * 0.75 * hit(9,10,12,150,93)
    return alpha * 255


def capture(page):
    return np.asarray(
        Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA"),
        dtype=np.int16,
    )


samples, nonzero, peak, paired = 0, 0, 0, 0
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM") or shutil.which("chromium"),headless=True)
    context = browser.new_context(viewport={"width":W,"height":H},device_scale_factor=1)
    svg = context.new_page()
    errors = []
    pages = [context.new_page() for _ in range(2)]
    for mode, page in zip(("exact","sampled"),pages):
        page.on("pageerror",lambda error: errors.append(str(error)))
        page.goto((ROOT / f"projected-{mode}.html").as_uri())
        page.evaluate("document.documentElement.style.background='transparent';document.body.style.background='transparent';document.querySelector('#play').style.display='none'")

    for pinhole, mode in [(False,"parallel"),(True,"pinhole")]:
        prior = {}
        unique = set()
        for f in (0,12,6,0):
            svg.goto((ROOT / f"projected-{mode}-{f}.svg").as_uri())
            outputs = [("SVG",capture(svg))]
            if not pinhole:
                for html_mode, page in zip(("exact","sampled"),pages):
                    page.evaluate("i => window.Animuse.render(i)",f)
                    outputs.append(("HTML "+html_mode,capture(page)))
            for name, image in outputs:
                assert image.shape == (H,W,4)
                if f == 0:
                    if name in prior:
                        assert np.array_equal(prior[name],image),(mode,name,"seek replay is history-dependent")
                    else:
                        prior[name] = image
                if name == "SVG":
                    unique.add(image.tobytes())
                for y in range(3,H,3):
                    for x in range(3,W,3):
                        target = expected(x+.5,y+.5,f,pinhole)
                        # Supersampled antialias boundaries vary by engine.
                        if any(expected(x+.5+dx,y+.5+dy,f,pinhole) != target
                               for dx in (-2,0,2) for dy in (-2,0,2)):
                            continue
                        r,g,b,a = image[y,x]
                        error = abs(a-target)
                        pair = abs(int(a)-int(outputs[0][1][y,x,3]))
                        peak, paired = max(peak,error), max(paired,pair)
                        assert error <= 5, (mode,name,f,x,y,a,target,error)
                        assert pair <= 4, (mode,name,f,x,y,a,outputs[0][1][y,x,3],pair)
                        samples += 1
                        if target > 4:
                            assert r >= 250 and g <= 4 and b <= 4,(mode,name,f,x,y,image[y,x])
                            nonzero += 1
        assert len(unique) == 3,(mode,"camera or drawing motion not propagated")
    assert not errors,errors
    browser.close()
assert nonzero > 1000
print(f"PASS {samples} independent projected alpha samples ({nonzero} visibly clipped), "
      f"max analytic error {peak:.3f}/255, paired alpha max {paired}/255; seek, pan/zoom and perspective yaw")
