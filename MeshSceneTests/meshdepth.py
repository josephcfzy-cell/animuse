"""Independent two-card thin-lens oracle and offline Animuse HTML playback."""
import sys, os, shutil, io, json, zipfile, base64, binascii
from pathlib import Path
from playwright.sync_api import sync_playwright
import numpy as np
from PIL import Image

folder = Path(sys.argv[1]).resolve()
names = sys.argv[2:] or ["Native"]
# Centroids of equal sub-triangles, on a physical five-sided entrance pupil.
corners = np.exp(2j*np.pi*np.arange(6)/5)
taps = []
for a,b in zip(corners,corners[1:]):
    c = (a+b)/6
    taps.extend((c, 2*c, c+a/2, c+b/2))

def to_linear(byte):
    s = byte/255
    return np.floor(.5 + 65535*np.where(s <= .04045, s/12.92, ((s+.055)/1.055)**2.4))

def oracle(focus):
    # Ray-cast native MSAA subpixels to two known rectangles. Each lens ray
    # re-evaluates visibility at the overlapping edge. Their straight RGBs
    # are from the front-lit materials with light=0, not read from the bake.
    y,x = np.indices((192,192),dtype=float) + 24
    shifts = np.array([.25, .75, .25, .75])
    coords = x[:,:,None]+shifts + 1j*(y[:,:,None]+np.repeat([.25,.75],2))
    alpha = np.zeros((192,192,1)); color = np.zeros((192,192,3))
    scale = 240*200**2 / (2*1.6*16*(1000*focus-200))
    for tap in taps:
        def sees(d,l,r,t):
            at = coords - tap*scale*(d-focus)/d
            return (at.real >= l) & (at.real < r) & (at.imag >= t) & (at.imag < 240-t)
        front = sees(7,82,116,52)
        rear = sees(13,63,183,63) & ~front
        n, m = front.sum(axis=-1,keepdims=True), rear.sum(axis=-1,keepdims=True)
        count = n+m
        rgb = np.floor((n*[231,11,11]+m*[11,11,231]+count//2)/np.maximum(count,1))
        a = (count*255+2)//4
        color += a*to_linear(rgb); alpha += a
    linear = color/(65535*np.maximum(1,alpha))
    srgb = np.where(linear<=.0031308,12.92*linear,1.055*linear**(1/2.4)-.055)
    return np.floor(.5+np.dstack((srgb*255,alpha/len(taps)))).astype(int)

expected = [oracle(f) for f in [7,10,13]]
base = None
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("CAMERA_BROWSER") or shutil.which("chromium"),
            args=["--disable-gpu","--disable-dev-shm-usage"],headless=True)
    for name in names:
        with zipfile.ZipFile(folder/(name+".animuse-pack")) as z:
            assert z.testzip() is None
            doc = json.loads(z.read("project.json"))
        layers = {l["id"]:l for l in doc["layers"]}
        assets = {a["id"]:a["pngBase64"] for a in doc["assets"]}
        root = next(l for l in layers.values() if l.get("meshStage"))
        m = root["meshStage"]
        assert m["projectPupil"] and m["projectRadius"] == .24 and m["frames"] == 3 and len(set(m["checksums"])) == 3
        if base is None: base = m["checksums"]
        assert base == m["checksums"]
        html = folder/(name+".html")
        source = html.read_text()
        page = browser.new_page(viewport={"width":240,"height":240}, offline=True)
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.goto(html.as_uri())
        losses,view_losses,transitions = [],[],[]
        for i,lid in enumerate(root["childIDs"]):
            b64 = assets[layers[lid]["assetID"]]
            png = base64.b64decode(b64,validate=True)
            assert b64 in source and binascii.crc32(png) == m["checksums"][i]
            image = np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"),dtype=int)
            delta = np.abs(expected[i]-image)
            losses.append(int(delta.max()))
            page.evaluate("""async n=>{
              document.getElementById('play').style.display='none';
              window.Animuse.render(n);
              await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));
            }""",i)
            dest = folder/f"{name}-{i:02}.png"
            page.screenshot(path=dest)
            seen = np.asarray(Image.open(dest).convert("RGB"),dtype=int)[24:216,24:216]
            alpha = image[:,:,3,None] / 255
            rgb = np.floor(.5+image[:,:,:3]*alpha + (1-alpha)*[17,23,45])
            view_losses.append(int(np.abs(seen-rgb).max()))
            r,b = seen[96,75:109,0],seen[96,134:180,2]
            transitions.append((int(((r>11)&(r<231)).sum()),int(((b>45)&(b<231)).sum())))
        page.close()
        print(name, "pack ΔRGBA",losses, "HTML ΔRGB",view_losses, "front/rear transition px",transitions,flush=True)
        assert max(losses) <= 1 and max(view_losses) <= 2 and not errors,errors
        assert transitions[0][0] == transitions[2][1] == 0
        assert transitions[0][1] > transitions[1][1] > 0 and transitions[2][0] > transitions[1][0] > 0
    browser.close()
print("PASS C06 · 110,592 RGBA pixels per path against independent 20-ray, 4-subsample visibility and photon-weighted mixture; offline browser playback checks intact.")
