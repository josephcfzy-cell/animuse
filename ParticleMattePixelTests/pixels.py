#!/usr/bin/env python3
"""Play the published HTML and load the standalone SVG in Chromium, then
compare their transparent pixels against a written-by-hand scene equation.

No invocation of Pose, the project files' geometric sample arrays, serialized
transforms, SVG paths, or cross-export comparison acts as the expected value.
"""
import io
import os
import re
from pathlib import Path
import shutil
import sys
from xml.etree import ElementTree as ET

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

W, H = 160, 96
Y, X = np.mgrid[0:H,0:W].astype(float) + 0.5
ORDER = [0,23,9,3,18,6,12,0]
MODE = os.environ.get("PARTICLE_MATTE_MODE")
VARIANTS = ("plain", "inverse") if MODE in ("source","source-no-raw") else ("plain","inverse","direct","routed","outline")

def inside(l,t,r,b):
    return (X >= l) & (X < r) & (Y >= t) & (Y < b)

def stamps(centers, radius, shape_alpha, skip, stroke=False):
    # Independent analytic circles; exclude the antialias band and allow a
    # genuinely curved cubic approximation in the renderer, not a pixel copy.
    one_minus = np.ones((H,W))
    for cx,cy in centers:
        d = np.hypot(X-cx,Y-cy)
        skip |= abs(d-radius) < 1.05
        remain = 1 - shape_alpha * (d < radius)
        if stroke:
            # Width six centered on the cubic circle, with authored alpha
            # B3 (179/255). Core Graphics paints fill, then stroke as a
            # separate operation. The overlap is part of the matte, not tint.
            for boundary in (radius-3,radius+3):
                skip |= abs(d-boundary) < 1.05
            ring = (d >= radius-3) & (d < radius+3)
            remain *= 1 - shape_alpha * (179/255) * ring
        one_minus *= remain
    return 1 - one_minus

def oracle(label,f):
    skip = np.zeros((H,W),dtype=bool)
    grains = stamps(((48+f,42),(60+f,42)),13,0.60,skip,stroke=label=="outline")
    # Crucial: opacity and mask are applied *once to the combined emitter*.
    # For the shared .60 + .60 center at opacity .50 this is .42, not .51.
    grains *= 0.50 + f/100
    if MODE != "source-no-raw":
        grains *= 0.90 * inside(37,29,119,72)
    stripe = 0.30 * inside(72,40,105,56)
    a = (1 - (1 - grains)*(1 - stripe)) * 0.82 * 0.79 * inside(42,18,89,79)
    b = a * 0.92 * 0.90 * 0.86 * inside(17,39,143,91)
    if label == "routed":
        alpha = stamps(((52+f/2,48),(79+f/2,48)),30,0.72,skip) * 0.52 * b * 0.91
    elif label == "direct":
        alpha = stamps(((52+f/2,48),(79+f/2,48)),30,0.72,skip) * 0.52 * b * 0.95
    else:
        alpha = ((1-b) if label == "inverse" else b) * 0.95 * 0.87
    return alpha,~skip

def pixels(page):
    return np.array(Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA"),
                    dtype=np.int16)

def check_cubic_markup(text):
    svg = ET.fromstring(re.search(r"<svg\b[\s\S]*?</svg>",text).group())
    sprite_nodes = [g for g in svg.iter() if g.attrib.get("id","").endswith("Sprite")]
    # The same authored stamped geometry remains independently editable in
    # both portable documents (no sampled polygon or bitmap substitution).
    pair = next((list(g) for g in sprite_nodes if len(g)==2 and
                 list(g)[0].get("fill","").upper()=="#1BE9AA"),None)
    assert pair is not None, "expected a separate fill and stroke of the custom cubic stamp"
    d = pair[0].attrib["d"]
    assert d == pair[1].attrib["d"] and d.count("C")==4 and d.endswith("Z")
    assert pair[0].get("fill-rule")=="nonzero" and pair[1].get("stroke-linejoin")=="round"
    assert abs(float(pair[0].get("fill-opacity"))-.60) <= 5.1e-7
    assert abs(float(pair[1].get("stroke-opacity"))-.60*179/255) <= 5.1e-7

root = Path(sys.argv[1]).resolve()
checks = 0
peak_oracle = 0
peak_pair = 0
images = 0
with sync_playwright() as p:
    chromium = os.environ.get("CHROMIUM") or shutil.which("chromium")
    browser = p.chromium.launch(executable_path=chromium,headless=True)
    context = browser.new_context(viewport={"width":W,"height":H},device_scale_factor=1)
    live,frame = context.new_page(),context.new_page()
    errors = []
    live.on("pageerror",lambda error: errors.append(str(error)))
    frame.on("pageerror",lambda error: errors.append(str(error)))
    for label in VARIANTS:
        if label == "outline":
            check_cubic_markup((root/(label+".html")).read_text())
            check_cubic_markup((root/(label+"-0.svg")).read_text())
        live.goto((root / (label+".html")).as_uri())
        live.evaluate("""() => {
          document.documentElement.style.background='transparent';
          document.body.style.background='transparent';
          document.querySelector('#play').style.display='none';
        }""")
        first = None
        motion_hash = set()
        for f in ORDER:
            live.evaluate("i => window.Animuse.render(i)",f)
            a = pixels(live)
            frame.goto((root / (label+f"-{f}.svg")).as_uri())
            b = pixels(frame)
            expected,interior = oracle(label,f)
            assert interior.sum() > W*H*0.88
            assert np.count_nonzero(expected[interior] > .02) > 60
            peak_pair = max(peak_pair,int(abs(a[:,:,3][interior]-b[:,:,3][interior]).max()))
            motion_hash.add(a.tobytes())
            if f == 0:
                if first is not None:
                    assert np.array_equal(a,first), (label,"history-dependent playback")
                else:
                    first = a.copy()
            for which,observed in (("live HTML",a),("static SVG",b)):
                assert observed.shape == (H,W,4),observed.shape
                err = abs(observed[:,:,3] - 255*expected)
                delta = float(err[interior].max())
                peak_oracle = max(peak_oracle,delta)
                # The outline adds a transparent paint operation before the
                # same six 8-bit alpha stages, allowing one extra half unit.
                if delta > (3.5 if label == "outline" else 3):
                    y,x = np.unravel_index(np.argmax(np.where(interior,err,-1)),(H,W))
                    raise AssertionError((label,which,f,int(x),int(y),
                                          int(observed[y,x,3]),float(expected[y,x]*255),delta))
                color = (44,114,255) if label in ("direct","routed") else (228,61,54)
                enough = interior & (observed[:,:,3] >= 13)
                # Compare premultiplied RGB at the measured alpha. Straight
                # RGB amplifies one rounding unit by 10x at alpha 25/255.
                assert np.count_nonzero(enough) > 30
                rgb_error = abs(observed[:,:,:3][enough]-color)*observed[:,:,3][enough,None]/255
                assert rgb_error.max() <= 1.7, (label,which,f,"wrong authored art/color",rgb_error.max())
                checks += int(interior.sum())
                images += 1
        assert len(motion_hash) == len(set(ORDER)),(label,"a frame has stale particle or alpha samples")
    assert not errors,errors
    browser.close()
print(f"PASS {images} Chromium SVG/interactive HTML images, {checks:,} independent interior alpha pixels;"
      f" max analytic error {peak_oracle:.3f}/255, max cross-output error {peak_pair}/255")
