"""Check the actual offline HTML player against a directly projected 3-D world.
No use of Animuse's precomputed matrices, CSS transforms or PNG positions.
Run after MeshSceneTests/run.sh (Native), or StudioChatTests (Chat Panel).
"""
from pathlib import Path
import base64, binascii, json, os, shutil, sys, zipfile
import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

folder = Path(sys.argv[1]).resolve()
names = sys.argv[2:] or ["Native"]
Y, X = np.indices((480, 480), dtype=float) + 0.5

def oracle(frame, sign, flatten=False):
    u = frame / 12
    v = 2*u - 1
    orbit_x, orbit_y, yaw, pitch, roll, hfov = np.radians(
        [24*v, 5*v, 28*v, 6*v, 8*v, 62-8*u])
    s, c = np.sin, np.cos
    def along(x,y):
        return np.array([s(x)*c(y),s(y),c(x)*c(y)])
    pivot = np.array([0.,0.,10.])
    eye = pivot - (10-1.2*v) * along(orbit_x, orbit_y)
    forward = along(yaw,pitch)
    right = np.array([c(yaw),0.,-s(yaw)])
    down = np.cross(forward, right)
    axes = np.array([c(roll)*right+s(roll)*down, c(roll)*down-s(roll)*right, forward])
    scale = 0.24*0.80*20*np.tan(np.pi/6)
    halfx, halfy = np.array([.65,.38]) / np.sqrt(2)
    p = []
    for sx, sy in [(-1,-1),(1,-1),(1,1),(-1,1)]:
        w = pivot + scale*np.array([halfx*sx, halfy*sy-sign*.57, 0 if flatten else -sign*.72])
        local = axes @ (w-eye)
        p.append(240+local[:2]*(240/np.tan(hfov/2))/local[2])
    pixels = np.ones_like(X,dtype=bool)
    for a,b in zip(p,p[1:]+p[:1]):
        pixels &= (b[0]-a[0])*(Y-a[1]) - (b[1]-a[1])*(X-a[0]) >= 0
    return pixels

def center(mask):
    assert mask.sum() > 1500
    return np.array([X[mask].mean(),Y[mask].mean()])

with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("CAMERA_BROWSER") or shutil.which("chromium"),
                    args=["--disable-gpu","--disable-dev-shm-usage"], headless=True)
    for name in names:
        with zipfile.ZipFile(folder/(name+".animuse-pack")) as z:
            assert z.testzip() is None
            doc = json.loads(z.read("project.json"))
        tracks = {l["id"]:l for l in doc["layers"]}
        assets = {a["id"]:a["pngBase64"] for a in doc["assets"]}
        root = next(l for l in tracks.values() if l.get("meshStage"))
        m = root["meshStage"]
        assert m["projectRadius"] == .24 and m["frames"] == 13 and len(set(m["checksums"])) == 13
        html = folder/(name+".html")
        source = html.read_text()
        for i,lid in enumerate(root["childIDs"]):
            b64 = assets[tracks[lid]["assetID"]]
            assert b64 in source and binascii.crc32(base64.b64decode(b64,validate=True)) == m["checksums"][i]
        page = browser.new_page(viewport={"width":480,"height":480}, offline=True)
        failures = []
        page.on("pageerror",lambda e:failures.append(str(e)))
        page.goto(html.as_uri())
        errors, overlaps, disparity = [], [], []
        for i in range(13):
            page.evaluate("""async n=>{
              document.getElementById('play').style.display='none';
              window.Animuse.render(n);
              await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));
            }""",i)
            dest = folder/f"{name}-{i:02}.png"
            page.screenshot(path=dest)
            rgb = np.asarray(Image.open(dest).convert("RGB"))
            red, blue = rgb[:,:,0], rgb[:,:,2]
            dx = []
            for sign, seen in [(1,(red>130)&(blue<100)),(-1,(blue>130)&(red<100))]:
                truth = oracle(i,sign)
                found = center(seen)
                errors.append(np.linalg.norm(found-center(truth)))
                overlaps.append((seen&truth).sum()/(seen|truth).sum())
                dx.append(found[0]-center(oracle(i,sign,True))[0])
            disparity.append(dx[0]-dx[1])
        assert not failures,failures
        assert max(errors)<2.5 and min(overlaps)>.91,(errors,overlaps)
        assert disparity[0] < -35 and abs(disparity[6])<2 and disparity[-1]>35,disparity
        print(f"PASS C02 {name} Chromium {browser.version}: {len(errors)} projected silhouettes / 13 frames; "
              f"max centroid error {max(errors):.3f}px, min IoU {min(overlaps):.4f}; depth-only disparity "
              f"{disparity[0]:.2f}/{disparity[6]:.2f}/{disparity[-1]:.2f}px vs flat.")
        page.close()
    browser.close()
