"""Offline pixel checks on the actual portable player. No SVG rasterizer shim."""
from pathlib import Path
from math import sin, cos, tan, radians
import os, sys, shutil
from PIL import Image
from playwright.sync_api import sync_playwright
import numpy as np

folder = Path(sys.argv[1]).resolve()
green, red, cyan, white = (0,255,0), (255,0,0), (0,255,255), (255,255,255)
errors = []

def dots(im, color):
    yy, xx = np.nonzero((im == color).all(axis=2))
    assert len(xx), color
    return xx + .5, yy + .5

def ray(x, y, z, orbit):
    # Independent 60°-lens construction. Measure signed offsets from
    # the pivot rather than consuming the player's serialized matrices.
    a = radians(orbit)
    f = 320 / tan(radians(30))
    dx, dy = (x-320)*10/f, (y-180)*10/f
    d = 10 + sin(a)*dx + cos(a)*(z-10)
    return np.array([320+f*(cos(a)*dx-sin(a)*(z-10))/d, 180+f*dy/d])

def check_center(img, color, xy, actual_scale=1, y_offset=0):
    xx, yy = dots(img, color)
    result = np.array([xx.mean(), yy.mean()])
    target = xy * actual_scale + np.array([0,y_offset])
    assert np.linalg.norm(result - target) < 2.5, (color, result, target)
    return round(float(result[0]), 2)

with sync_playwright() as p:
    browser = p.chromium.launch(
        executable_path=os.environ.get("CAMERA_BROWSER") or shutil.which("chromium"),
        args=["--disable-gpu", "--disable-dev-shm-usage"], headless=True)
    page = browser.new_page(viewport={"width":640,"height":360}, offline=True)
    page.on("pageerror", lambda e: errors.append(str(e)))
    current = [None]

    def render(name, frame=0):
        if current[0] != name:
            page.goto((folder/(name+".html")).as_uri())
            current[0] = name
        page.evaluate("""frame => {
            document.getElementById('play').style.display='none';
            window.Animuse.render(frame);
        }""", frame)
        where = folder / (name+"-"+str(frame)+".png")
        page.screenshot(path=where)
        return np.asarray(Image.open(where).convert("RGB"))

    flat = render("flat")
    neutral = render("neutral")
    assert np.array_equal((flat == green).all(axis=2),(neutral == green).all(axis=2))
    assert np.array_equal(neutral,render("orbit"))
    near_x, far_x = [], []
    for frame, angle in [(0,0),(12,15),(24,30)]:
        image = render("orbit",frame)
        near_x.append(check_center(image, red, ray(221,95,7,angle)))
        far_x.append(check_center(image, cyan, ray(524,380,15,angle)))
    assert near_x[0] < near_x[1] < near_x[2] and far_x[0] > far_x[1] > far_x[2]
    # A real trapezoid. Under a 2-D affine, both sides would have equal height.
    def height_at(x):
        return int((image[:,x] == green).all(axis=1).sum())
    assert height_at(146) - height_at(444) > 45
    mixed = render("mixed",24)
    xs, ys = dots(mixed,green)
    assert abs(xs.min()-106) < 3
    assert abs(xs.max()-531) < 3 and abs(ys.min()-14) < 3 and abs(ys.max()-274) < 3
    assert tuple(render("reverse")[180,320]) == cyan
    mask_x = [check_center(render("mask",f),white,ray(x,180,7,a))
              for f,x,a in [(0,320,0),(24,290,30)]]
    focus = render("focus",24)
    assert np.array_equal((image == green).all(axis=2),(focus == green).all(axis=2))
    assert ((focus == red).all(axis=2)).sum() < 100
    assert ((image == red).all(axis=2)).sum() > 650
    page.set_viewport_size({"width":480, "height":540})
    small = render("orbit",12)
    check_center(small,red,ray(221,95,7,15),0.75,135)
    assert not errors, errors
    print("PASS HTML pixels Chromium",browser.version,"front X",near_x,"rear X",far_x,
          "moving matte X",mask_x,"perspective sides",height_at(146),height_at(444),
          "mixed lens, DOF, reverse-Z and portrait fit")
    browser.close()
