"""Optional independent raster playback checks. Needs Chromium, Playwright, PIL, NumPy."""
import io
import math
from pathlib import Path
import random
import os
import shutil
import sys
import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

root=Path(sys.argv[1]).resolve()
# Independent curve inversion: x=40+240*u, y=78-112*u*(1-u).
grid=np.linspace(0,1,50001)
arc=np.r_[0.,np.cumsum(np.hypot(240*np.diff(grid),112*np.diff(grid*(1-grid))))]
u=np.interp(np.linspace(0,arc[-1],5),arc,grid)
x=40+240*u
y=78-112*u*(1-u)
def render(page):
    return np.asarray(Image.open(io.BytesIO(page.screenshot())).convert("RGB"),dtype=float)

worst=0.0
images={}
def inspect(rgb, frame):
    global worst
    k=frame-frame%3
    for j in range(5):
        # The two inputs have different hues. Sample only the expected colour
        # in each spatial window so a swapped slot cannot pass as a centroid.
        band=rgb[:,int(x[j])-16:int(x[j])+16,:]
        q=band[:,:,2]-band[:,:,0] if j%2 else band[:,:,0]-band[:,:,2]
        if not j%2:
            alpha=1-0.4*max(0,k-2*j)/24
            assert abs(q.max()-238*alpha)<4, ("per-particle alpha",frame,j,q.max(),alpha)
        q=np.maximum(q-12,0)
        assert q.sum()>6000, (frame,j,q.sum())
        yy,xx=np.indices(q.shape)
        cx=(q*(xx+int(x[j])-15.5)).sum()/q.sum()
        cy=(q*(yy+0.5)).sum()/q.sum()
        expected=(x[j],y[j]+2*k+max(0,k-2*j))
        err=math.dist([cx,cy],expected)
        worst=max(worst,err)
        assert err<0.7, (frame,j,err,cx,cy,expected)
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.environ.get("CHROMIUM") or shutil.which("chromium"),headless=True)
    context=browser.new_context(viewport={"width":320,"height":180},device_scale_factor=1)
    html=context.new_page()
    html.goto((root/"particles.html").as_uri())
    assert html.evaluate("window.Animuse.data.fps") == 24
    html.evaluate("document.querySelector('#play').style.display='none'")
    svg=context.new_page()
    order=list(range(24))
    random.Random(173).shuffle(order)
    for frame in order:
        html.evaluate("i => window.Animuse.render(i)",frame)
        shot=render(html)
        inspect(shot,frame)
        images[frame]=shot
        svg.goto((root/("%03d.svg"%frame)).as_uri())
        inspect(render(svg),frame)
    for i in range(24):
        assert np.array_equal(images[i],images[i-i%3]), ("cadence", i)
    assert len({image.tobytes() for image in images.values()})==8
    browser.close()
print("Curve particles: 24 random-access HTML frames + 24 standalone SVG frames, 240 centres, maximum error %.4f px."%worst)
