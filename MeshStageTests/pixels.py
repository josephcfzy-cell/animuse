"""Offline browser verification of real HTMExport packs and their Apple-path sRGB PNG samples."""
import base64,io,json,os,shutil,sys,zipfile
from pathlib import Path
from PIL import Image
from playwright.sync_api import sync_playwright
import numpy as np

out = Path(sys.argv[1]).resolve()
errors=[]
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.environ.get("MESH_BROWSER") or shutil.which("chromium"),
                               args=["--disable-gpu","--disable-dev-shm-usage"],headless=True)
    page=browser.new_page(viewport={"width":480,"height":480},offline=True)
    page.on("pageerror",lambda err: errors.append(str(err)))
    samples={}
    for name,frames in [("cross",[0]),("lathe",[0]),("inflate",[0]),("cube",[0,2,4,6,8,16]),("dolly",[0,4]),("bolt",[0,6,12,18,23])]:
        with zipfile.ZipFile(out/(name+".animuse-pack")) as z:
            doc=json.loads(z.read("project.json"))
        root=next(l for l in doc["layers"] if "meshStage" in l)
        layers={l["id"]:l for l in doc["layers"]}
        assets={a["id"]:a for a in doc["assets"]}
        page.goto((out/(name+".html")).as_uri(),wait_until="load")
        for f in frames:
            page.evaluate("""f=>{document.getElementById("play").style.display="none";window.Animuse.render(f)}""",f)
            path=out/f"{name}-{f}.png"
            page.screenshot(path=path)
            image=np.asarray(Image.open(path).convert("RGB"))
            samples[name,f]=image
            index=min(f,len(root["childIDs"])-1)
            source=assets[layers[root["childIDs"][index]]["assetID"]]
            png=Image.open(io.BytesIO(base64.b64decode(source["pngBase64"])))
            assert "srgb" in png.info and png.mode=="RGBA" and png.size==(384,384),png.info
            # Actual browser composite vs independent source decode and flat alpha compositing.
            expected=Image.new("RGB",(480,480),doc["backgroundHex"])
            expected.paste(png,(48,48),png.getchannel("A"))
            error=np.abs(image.astype(int)-np.asarray(expected).astype(int))
            assert error.max() <= 2,(name,f,error.max(),error.mean())
    assert not errors,errors
    cross=samples["cross",0]
    assert int(cross[240,267,0])-int(cross[240,213,0])>60
    assert np.array_equal(samples["cube",8],samples["cube",16])
    def mask(name,frame):
        im=samples[name,frame]
        return im[:,:,2]>64
    # A perspective side face is narrower towards the far end; an affine
    # deformation of this box would have a constant height for this pose.
    center,edge=[int(mask("cube",4)[:,x].sum()) for x in [240,349]]
    assert center-edge>45,(center,edge)
    assert mask("dolly",0).sum()<mask("cube",0).sum()*0.64
    assert len({samples["bolt",f].tobytes() for f in [0,6,12,18,23]})==5
    browser.close()
    print("PASS Chromium",browser.version,len(samples),"rendered frames vs independent sRGB composites; 45° center/side heights",center,edge,"crossing faces, dolly, holds, animated extrusion")
