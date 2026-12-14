"""L11 acceptance: inspect editable pack + independently decode HTML & SVG.
Run: python3 -B LayerEffectTests/output.py DIR Editor [Chat Panel]
Pillow, numpy, Playwright, Chromium and system Cairo/librsvg required.
"""
import ctypes as c
import io
import json
import os
from pathlib import Path
import shutil
import sys
import zipfile
import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render

W,H = 448,192
root = Path(sys.argv[1]).resolve()
labels = sys.argv[2:] or ["Editor"]
render.setup('<svg xmlns="http://www.w3.org/2000/svg"><g id="cam"/></svg>',W,H)

def raster(path):
    raw = path.read_bytes()
    handle = render.rsvg.rsvg_handle_new_from_data(raw,len(raw),None)
    assert handle, path
    surface = render.cairo.cairo_image_surface_create(0,W,H)
    ctx = render.cairo.cairo_create(surface)
    try:
        viewport = (c.c_double*4)(0,0,W,H)
        assert render.rsvg.rsvg_handle_render_document(handle,ctx,viewport,None),path
        render.cairo.cairo_surface_flush(surface)
        assert not render.cairo.cairo_surface_status(surface)
        assert render.cairo.cairo_image_surface_get_stride(surface) == W*4
        raw = c.string_at(render.cairo.cairo_image_surface_get_data(surface),W*H*4)
        return np.frombuffer(raw,dtype=np.uint8).reshape(H,W,4)[:,:,2::-1].copy()
    finally:
        render.cairo.cairo_destroy(ctx)
        render.cairo.cairo_surface_destroy(surface)
        render.glib.g_object_unref(handle)

def probes(rows,desc):
    first,mid,last = rows[0],rows[12],rows[24]
    for f,im in rows.items():
        assert im.shape == (H,W,3)
        # The four untransformed white source squares stay exactly in place.
        assert np.min(im[96,[56,168,280,392]]) >= 220,(desc,f,"source")
        assert im[0,0].max() <= 1
    # Cast silhouette must travel -24px to +24px through orange at midpoint.
    assert first[108,22,0]>230 and first[108,22,1]<10 and first[108,90,0]<10,desc
    assert last[108,90,0]>230 and last[108,90,1]>230 and last[108,22,0]<10,desc
    assert mid[122,56,0]>230 and 115 <= mid[122,56,1] <= 140,desc
    # A halo is separate from the source, with animated reach and a changing tint.
    assert first[96,194,2] < 6 and last[96,194,2]>30 and last[96,194,1]>30,desc
    assert last[96,194,0] < 5 and mid[96,194,2]>mid[96,194,1]>5,desc
    # Six width positions probe the outgoing smoothstep, not merely on/off.
    for f in [0,6,12,18,24,29]:
        u = min(f/24,1)
        target = 2+10*u*u*(3-2*u)
        count = int((rows[f][96,300:336].max(axis=1)>35).sum())
        assert abs(count-target)<1.6,(desc,f,"outline",count,target)
    assert first[96,301,0]>230 and first[96,301,2]>230 and first[96,301,1]<10,desc
    assert last[96,309,1]>230 and last[96,309,0]<10 and last[96,309,2]<10,desc
    # Blur widens the edge on the fourth square, without moving its centroid.
    assert first[96,416,0] == 0 and 5 < mid[96,416,0] < last[96,416,0],desc
    assert first[96,408,0] > mid[96,408,0] > last[96,408,0],desc
    assert np.array_equal(rows[24],rows[29]),(desc,"tail is not held")
    return {"shadow":mid[122,56].tolist(),"halo":last[96,194].tolist(),
            "edge":last[96,309].tolist(),"blur":[int(rows[f][96,416,0]) for f in [0,12,24]]}

stats = {}
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("CAMERA_BROWSER") or shutil.which("chromium"),
            args=["--disable-gpu","--disable-dev-shm-usage"],headless=True)
    for label in labels:
        with zipfile.ZipFile(root/(label+".animuse-pack")) as z:
            assert z.testzip() is None
            doc = json.loads(z.read("project.json"))
            layers = doc["layers"]
            assert len(layers)==4
            for layer,slot in zip(layers,["shadow","glow","outline","blur"]):
                keys = layer["effects"]["keys"]
                assert [(k["slot"],k["time"]) for k in keys]==[(slot,0),(slot,1)]
        live,stills = {},{}
        page = browser.new_page(viewport={"width":W,"height":H},offline=True)
        errors = []
        page.on("pageerror",lambda e:errors.append(str(e)))
        page.goto((root/(label+".html")).as_uri())
        for f in [24,0,12,6,29,18,0]:
            page.evaluate("""async n=>{
              document.getElementById('play').style.display='none';
              window.Animuse.render(n);
              await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));
            }""",f)
            shot = np.asarray(Image.open(io.BytesIO(page.screenshot())).convert("RGB"))
            if f in live:
                assert np.array_equal(live[f],shot),"non-deterministic re-seek"
            else:
                live[f] = shot
                stills[f] = raster(root/f"{label}-{f}.svg")
        assert not errors,errors
        page.close()
        for renderer,collection in [("HTML",live),("SVG",stills)]:
            evidence = np.concatenate([collection[f] for f in [0,12,24]],axis=0)
            Image.fromarray(evidence).save(root/f"{label}-{renderer}.png")
            stats[label+"-"+renderer] = probes(collection,label+renderer)
    browser.close()
(root/"pixels.json").write_text(json.dumps(stats,indent=2)+"\n",encoding="utf-8")
print("PASS L11 OUTPUT:",len(labels),"editable pack(s), 6 nonsequential frames + exact re-seek in Chromium, separate 6 librsvg stills each:",stats)
