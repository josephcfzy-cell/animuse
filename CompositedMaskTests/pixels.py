"""Compare nested-portable output to an independent straight-alpha oracle."""
import io
import os
from pathlib import Path
import shutil
import sys

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1]).resolve()
def inside(x,y,x1,x2,y1,y2):
    return x1 <= x < x2 and y1 <= y < y2

def source(x,y,f):
    d = 4*f//3
    left = .6 if inside(x,y,20+d,78+d,16,66) else 0
    right = .4 if inside(x,y,48,104,32,82) else 0
    effect = 1 if inside(x,y,113,121,30,50) or inside(x,y,127,135,30,50) else 0
    a = (1-(1-left)*(1-right)*(1-effect)) * .5
    a *= .8 if inside(x,y,16,140,8,72) else 0
    b = a * .9 * .8
    return b * (.75 if inside(x,y,10,147,24,88) else 0)

def expected(label,x,y,f):
    alpha = source(x,y,f)
    if label == "grow":
        alpha = max(source(x+dx,y+dy,f) for dx in [-1,0,1] for dy in [-1,0,1])
    if label == "inverse":
        alpha = 1-alpha
    if label == "subtract":
        return (1-.9*alpha) * .75 * 255
    return alpha * .9 * .75 * 255

def capture(page):
    image = Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA")
    return np.asarray(image,dtype=int)

checks = 0
peak = 0
paired = 0
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM") or shutil.which("chromium"),headless=True)
    context = browser.new_context(viewport={"width":160,"height":96},device_scale_factor=1)
    html, svg = context.new_page(), context.new_page()
    html_errors = []
    html.on("pageerror", lambda error: html_errors.append(str(error)))
    for label in ["plain","inverse","subtract","grow"]:
        html.goto((root/(label+".html")).as_uri())
        html.evaluate("document.documentElement.style.background='transparent';document.body.style.background='transparent';document.querySelector('#play').style.display='none'")
        initial = None
        for f in [0,12,6,0]:
            html.evaluate("i => window.Animuse.render(i)",f)
            a = capture(html)
            svg.goto((root/(label+f"-{f}.svg")).as_uri())
            b = capture(svg)
            paired = max(paired,int(np.abs(a[:,:,3]-b[:,:,3]).max()))
            if f == 0:
                if initial is not None:
                    assert np.array_equal(initial,a),"history-dependent HTML"
                else:
                    initial = a.copy()
            for name, observed in [("HTML",a),("SVG",b)]:
                assert observed.shape == (96,160,4),observed.shape
                for y in [12,27,38,60,70,78,90]:
                    for x in [8,19,27,35,42,55,69,84,95,109,126,131,135,151]:
                        r,g,blue,alpha = observed[y,x]
                        target = expected(label,x,y,f)
                        error=abs(alpha-target)
                        peak=max(peak,error)
                        checks += 1
                        assert error <= 5, (label,name,f,x,y,alpha,target,error)
                        if alpha > 3:
                            assert r>=252 and g<=2 and blue<=2, (label,name,f,x,y,observed[y,x])
    html.goto((root/"title.html").as_uri())
    html.evaluate("document.documentElement.style.background='transparent';document.body.style.background='transparent';document.querySelector('#play').style.display='none'")
    first_alpha = None
    text_pixels = 0
    for f in (0,12,0):
        html.evaluate("i => window.Animuse.render(i)",f)
        raster = capture(html)
        svg.goto((root/f"title-{f}.svg").as_uri())
        reference = capture(svg)
        # Font outlines can differ between machines. On one rasterizer, the
        # glyph texture must move exactly 28 px and the two formats must agree.
        alpha = raster[:,:,3]
        assert np.array_equal(alpha,reference[:,:,3]), (f,"HTML/SVG text alpha mismatch")
        red = alpha > 16
        assert red.any() and alpha.max() == 191, (f,"missing 75% glyph coverage")
        assert (raster[red,0] >= 250).all() and (raster[red,1:3] <= 3).all(), (f,"not red through glyph")
        text_pixels += int(np.count_nonzero(alpha))
        if first_alpha is None:
            first_alpha = alpha
            assert not np.any(first_alpha[:,-28:]), "test glyph would wrap on translation"
        else:
            aligned = np.roll(first_alpha,28 if f==12 else 0,axis=1)
            assert np.array_equal(aligned,alpha), (f,"glyph did not follow its animation or seek")
    print(f"PASS text matte: {text_pixels} visible Alpha samples; both formats agree and glyph moved exactly 28 px")
    assert not html_errors, html_errors
    browser.close()
print(f"PASS {checks} independent HTML/SVG nested matte pixels; maximum oracle error {peak:.3f}/255, cross-render alpha max {paired}/255")
