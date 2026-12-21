"""Analytic in-fill pigment and opacity oracle for the reopened editable pack."""
import io
import json
import os
from pathlib import Path
import sys

import numpy as np
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

ROOT = Path(sys.argv[1]).resolve()
W,H = 396,240

def triangle(q, vertices):
    a,b,c = np.array(vertices)
    inv = np.linalg.inv(np.stack([b-a,c-a],axis=1))
    u,v = ((q-a) @ inv.T).T
    return np.stack([1-u-v,u,v],axis=1)

def colours(frame, query):
    t = min(1,frame/18)
    e = 4*t**3 if t < .5 else 1-4*(1-t)**3
    a,b,c,d = (24,36),(152-8*e,36+19*e),(152,132),(24,132)
    triangles = [(a,b,c),(a,c,d),((208,29),(366,29),(244,163))]
    chips = np.array([[255,32,32],[32,143.5,32],[32,32,255],[255,32,32],
                      [255,0,0],[0,255,0],[0,0,255]])
    samples = []
    for j,(vertices,index) in enumerate(zip(triangles,[[0,1,2],[0,2,3],[4,5,6]])):
        weights = triangle(query,vertices)
        # No comparison includes edge, outline, or texture clamp at AA.
        mask = np.min(weights,axis=1) > .034
        samples.append((mask, weights[mask] @ chips[index], 144 if j < 2 else 255))
    return samples

def from_surface(raw):
    pix = np.frombuffer(raw,dtype=np.uint8).reshape(H,W,4).astype(float)
    rgb = 255*pix[:,:,[2,1,0]]/np.maximum(1,pix[:,:,3:])
    return np.concatenate([rgb,pix[:,:,3:]],axis=2)

def exact_svg(path):
    svg = path.read_text()
    render.setup(svg.replace("</svg>",'<g id="cam"/></svg>'),W,H)
    return from_surface(render.frame(json.dumps([0,{}]))[1])

def screenshots(path, order):
    binary = os.environ.get("POINT_COLOR_BROWSER")
    if not binary:
        return {}
    from playwright.sync_api import sync_playwright
    results,errors = {},[]
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=binary,args=["--disable-gpu","--disable-dev-shm-usage"])
        page = browser.new_page(viewport={"width":W,"height":H},offline=True)
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.goto(path.as_uri())
        page.evaluate("""() => {
          document.body.style.background='transparent';
          document.documentElement.style.background='transparent';
          document.getElementById('play').style.display='none';
        }""")
        for f in order:
            page.evaluate("""async f => {
              window.Animuse.render(f);
              await Promise.all(Array.from(document.querySelectorAll('image'), icon => {
                const preload = new Image();
                preload.src = icon.getAttribute('href');
                return preload.decode();
              }));
              await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            }""",f)
            results[f] = np.asarray(Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA"),dtype=float)
        browser.close()
    assert not errors,errors
    return results

def read(name, order, browser=True):
    folder = ROOT / name
    path = folder / "proof.html"
    page,svg,data = render.extract(path)
    assert (data["w"],data["h"]) == (W,H) and not data.get("spread"),data.keys()
    browser_pics = screenshots(path,order) if browser else {}
    result = {}
    for f,raw in render.frames(path,svg,W,H,1,order):
        result["node",f] = from_surface(raw)
        result["svg",f] = exact_svg(folder / f"{f}.svg")
        if browser_pics:
            result["browser",f] = browser_pics[f]
    assert len(result) == len(order)*(3 if browser_pics else 2)
    return result

grid = np.stack(np.meshgrid(np.arange(W)+.5,np.arange(H)+.5),axis=-1).reshape(-1,2)
worst = tested = flat_rejected = 0
art = read("art",[18,0,23,6,12])
for (backend,f),pic in art.items():
    row = pic.reshape(-1,4)
    for mask,expected,alpha in colours(f,grid):
        actual = row[mask]
        assert np.max(abs(actual[:,3]-alpha)) <= 2,(backend,f,alpha,np.unique(actual[:,3]))
        error = np.max(abs(actual[:,:3]-expected))
        assert error < 7,(backend,f,error)
        worst = max(worst,error)
        tested += len(actual)
        flat_rejected += np.sum(np.max(abs(expected-32),axis=1)>40)
    # At frame zero stroke adds white exactly where the border used to be;
    # no pigment leaks outside the triangle or unpainted canvas.
    assert np.all(pic[190,215] == 0)
    if f == 0:
        assert np.min(pic[35,80,:3]) > 225 and pic[35,80,3] > 180,(backend,pic[35,80])

belt = read("thin-rotation",[18,6,23,0,12])
thin_tested = 0
for (backend,f),pic in belt.items():
    u = min(1,f/18)
    phase = 4*u**3 if u < .5 else 1-4*(1-u)**3
    angle = phase*np.pi/4
    cs,sn = np.cos(angle),np.sin(angle)
    local = (grid-[120,120]) @ np.array([[cs,-sn],[sn,cs]]) + [120,120]
    selected = (local[:,0] > 64) & (local[:,0] < 252) & (abs(local[:,1]-92) < .6)
    actual = pic.reshape(-1,4)[selected]
    red = (260-local[selected,0])/204
    expected = 255*np.stack([red,np.zeros_like(red),1-red],axis=1)
    assert len(actual) > 180,(backend,f,len(actual))
    assert np.max(abs(actual[:,3]-255)) <= 1,(backend,f,actual[:,3].min())
    error = np.max(abs(actual[:,:3]-expected))
    assert error < 3,(backend,f,error)
    worst = max(worst,error)
    thin_tested += len(actual)
mask_pixels = 0
for name in ["mask","composite"]:
    mask = read(name,[23,0,12],browser=False)
    baseline = read(name+"-baseline",[23,0,12],browser=False)
    for key in mask:
        assert np.array_equal(mask[key],baseline[key]),(name,key)
        assert 139 <= mask[key][83,70,3] <= 146 and mask[key][190,215,3] == 0,(name,key)
        assert np.max(abs(mask[key][76,250,:3]-np.array([34,136,204]))) < 2,(name,key)
        mask_pixels += W*H
# Independently decode the uncompressed sRGB PNG. Round the analytical
# barycentric result before the image's antialias/resampling is involved.
pic = np.array(Image.open(ROOT/"sourcePigment.png").convert("RGB"),dtype=float)
N=97
u,v = np.meshgrid((np.arange(N)+.5)/N,(np.arange(N)+.5)/N)
different = np.maximum(u-v,0)
expected = np.stack([(1-u)*255+32*u,32+111.5*different,32+223*np.minimum(u,v)],axis=-1)
assert np.max(abs(pic-expected)) <= .5+1e-9
assert flat_rejected >= 1000
print(f"PASS {tested:,} interior samples across {len(art)} reopened frames plus "
      f"{thin_tested:,} in {len(belt)} thin rotating frames (max RGB error {worst:.3f}/255); "
      f"{flat_rejected:,} reject flat fill, {mask_pixels:,} simple and composited mask pixels unchanged, "
      "and all 9,409 PNG samples within half a code.")
