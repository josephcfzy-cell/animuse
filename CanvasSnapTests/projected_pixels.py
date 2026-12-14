"""Act on the reopened project export, not screenshots drawn by a test shim."""
from pathlib import Path
import json, math, os, shutil, sys
from PIL import Image
from playwright.sync_api import sync_playwright
import numpy as np

out = Path(sys.argv[1]).resolve()
x,y,u,v = json.loads((out/"Projected-Wing.json").read_text())
assert (u,v)==(544,192) and u % 32 == 0 and v % 32 == 0
errors=[]
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.environ.get("CAMERA_BROWSER") or shutil.which("chromium"),
                                 args=["--disable-gpu","--disable-dev-shm-usage"],headless=True)
    page = browser.new_page(viewport={"width":640,"height":360},offline=True)
    page.on("pageerror",lambda e: errors.append(str(e)))
    page.goto((out/"Projected-Wing.html").as_uri())
    def sample(frame):
        page.evaluate("f=>{document.getElementById('play').style.display='none';window.Animuse.render(f);}",frame)
        path=out/f"Projected-Wing-{frame}.png"
        page.screenshot(path=path)
        rgb=np.asarray(Image.open(path).convert('RGB'))
        yy,xx=np.nonzero((rgb[:,:,0]>120)&(rgb[:,:,1]>55)&(rgb[:,:,2]<110))
        assert len(xx)>1000,("wing missing",len(xx))
        end=xx.max()
        tip=(float(end)+.5,float(yy[xx>=end-1].mean())+.5)
        dot=(rgb==[73,218,187]).all(axis=2)
        assert dot.sum()>150,"stable other drawing missing"
        return tip,dot
    before, mark=sample(0)
    after, witness=sample(24)
    assert math.dist(before,(x,y))<3.5,(before,x,y)
    assert math.dist(after,(u,v))<3.5,(after,u,v)
    assert math.dist(before,after)>20
    assert np.array_equal(mark,witness) and not errors,errors
    print("PASS offline HTML Chromium",browser.version,"weighted projected tip",before,"→",after,"target",(u,v),"stable witness pixels",mark.sum())
    browser.close()
