#!/usr/bin/env python3
"""Independently raster-check a timed curve-bank project in Chromium.

Expected alpha/shape/clock come only from the closed-form hand-authored plate
below. No reading Pose, emitted curve samples, paths, or per-stamp attributes
to predict pixels. HTML replays the actual downloadable script; SVG loads as a
normal standalone document.
"""
import io
import os
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

W, H = 176, 104
Y, X = np.mgrid[:H,:W].astype(float) + .5
ORDER = [0,29,12,9,26,15,14,3,6,19,2,11,24,0]

def window(l,t,r,b):
    return (X >= l) & (X < r) & (Y >= t) & (Y < b)

def expected(label, frame):
    quad = label == "quadratic"
    direct = label == "receiving"
    interval, shift, loop, n = (4,-1,9,3) if quad else (3,2,8,5)
    held = frame - frame % interval
    if not quad and held == 12:
        return np.zeros((H,W)), np.ones((H,W),dtype=bool)
    skip = np.zeros((H,W),dtype=bool)
    by_emitter = [np.ones((H,W)),np.ones((H,W))]
    for slot in range(n):
        # Endpoints/midpoint of the symmetric quadratic are at exact
        # arc fractions 0/1/2 regardless of path approximator subdivision.
        # The straight path is authored in reverse; tangent orientation
        # reverses its upward/per-stamp local y offsets.
        age_frames = max(0,held-slot*shift)%loop
        dt = age_frames*(1001/24000 if quad else 1/24)
        cx = (134-48*slot if quad else 136-24*slot) + frame*.25 + (-12 if quad else 12)*dt
        cy = ((31 if slot==1 else 57) if quad else 38) + (0.25 if quad else .5)*held
        cy += 24*dt*dt + (0.75 if quad else -.75)*age_frames
        radius, alpha = (16,0.75*(.45+.02*age_frames)) if slot%2==0 else (13,0.60*(.62+.01*age_frames))
        d = np.hypot(X-cx,Y-cy)
        skip |= abs(d-radius) < 1.10
        by_emitter[slot%2] *= 1 - alpha * (d < radius)
    a,b = [1-q for q in by_emitter]
    if direct:
        # One stencil per combined emitter, before the two separate
        # emitters are composited in the isolated bank.
        multiplier = 0.82*0.88*0.85*window(49,35,123,76)
        a,b = a*multiplier,b*multiplier
        result = (1-(1-a)*(1-b))*0.79
    else:
        bank = (1-(1-a)*(1-b))*0.79
        second = bank*0.91*0.87*0.88*window(32,37,140,78)
        result = (1-second if quad else second)*0.93*0.86
    return result,~skip

def image(page):
    b = page.screenshot(omit_background=True)
    return np.asarray(Image.open(io.BytesIO(b)).convert("RGBA"),dtype=np.int16)

def blank_page(page):
    page.evaluate("""() => {
        document.documentElement.style.background='transparent';
        document.body.style.background='transparent';
        document.querySelector('#play').style.display='none';
    }""")

root = Path(sys.argv[1]).resolve()
checks = captures = 0
hi = hi_cross = 0
details = {}
negative = os.environ.get("CURVE_MATTE_WRONG_HOLD") == "1"

with sync_playwright() as p:
    chrome = os.environ.get("CHROMIUM") or shutil.which("chromium")
    browser = p.chromium.launch(executable_path=chrome,headless=True)
    context = browser.new_context(viewport={"width":W,"height":H},device_scale_factor=1)
    live,static = context.new_page(),context.new_page()
    for label in (["straight"] if negative else ["straight","quadratic","receiving"]):
        live.goto((root/(label+".html")).as_uri())
        blank_page(live)
        if label == "quadratic":
            assert live.evaluate("() => [Animuse.data.fpsNumerator, Animuse.data.fpsDenominator]") == [24000,1001]
        first = None
        for f in ([12] if negative else ORDER):
            expect,inside = expected(label,f)
            live.evaluate("i => window.Animuse.render(i)",9 if negative else f)
            h = image(live)
            static.goto((root/(label+f"-{f}.svg")).as_uri())
            s = image(static)
            if f == 0:
                if first is None: first = h
                else: assert np.array_equal(first,h), (label,"not repeatable after out-of-order seek")
            cross = int(abs(h[:,:,3][inside]-s[:,:,3][inside]).max())
            hi_cross = max(hi_cross,cross)
            assert inside.sum() > W*H*.90
            for format_name,actual in [("HTML",h),("SVG",s)]:
                assert actual.shape == (H,W,4)
                e = abs(actual[:,:,3]-255*expect)
                peak = float(e[inside].max())
                if peak > 3.5:
                    y,x = np.unravel_index(np.argmax(np.where(inside,e,-1)),e.shape)
                    raise AssertionError((label,format_name,f,int(x),int(y),int(actual[y,x,3]),float(expect[y,x]*255),peak))
                hi = max(hi,peak)
                details.setdefault(label,[0,0])
                details[label][0] = max(details[label][0],peak)
                details[label][1] = max(details[label][1],cross)
                active = inside & (actual[:,:,3]>=16)
                if np.count_nonzero(expect) == 0:
                    assert not active.any(), (label,format_name,f,"collapsed blank leaked")
                else:
                    assert active.sum()>40
                    color = [36,140,255] if label == "receiving" else [221,72,57]
                    err_rgb = abs(actual[:,:,:3][active]-color)*actual[:,:,3][active,None]/255
                    assert err_rgb.max() <= 1.8, (label,format_name,f,"leaked masked-source color",err_rgb.max())
                checks += int(inside.sum())
                captures += 1
    browser.close()
assert not negative,"negative control should fail when a populated cadence hold is replayed on a collapsed frame"
print(f"PASS {captures} Chromium curve/matte images, {checks:,} alpha interior pixels,"
      f" max oracle {hi:.3f}/255, cross output {hi_cross}/255")
for label,(a,b) in details.items():
    print(f"  {label}: oracle {a:.3f}/255, HTML-SVG {b}/255")
