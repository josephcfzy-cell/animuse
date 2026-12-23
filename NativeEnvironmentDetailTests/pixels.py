"""Independent CPU raster/footprint observation, not an in-app art-grade estimate."""
from pathlib import Path
import sys
from xml.etree import ElementTree as ET
from PIL import Image, ImageDraw, ImageFilter
import numpy as np
import importlib.util
art=Path(__file__).resolve().parents[1]/"ArtPipelineTests"/"pixels.py"
spec=importlib.util.spec_from_file_location("animuse_pixel_oracle",art); p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
root=Path(sys.argv[1])
def paint(path): return p.pixels(ET.parse(path).getroot(),480,320)
quad=[(42,43),(365,81),(444,263),(23,242)]
mask=Image.new("L",(480,320));ImageDraw.Draw(mask).polygon(quad,fill=255);inside=np.asarray(mask.filter(ImageFilter.MaxFilter(3)))>0
yy,xx=np.indices((320,480))
for k in ["reflectionRuns","woodGrain","rainVeil"]:
    source=paint(root/(k+".svg")); native=paint(root/k/"reopened.svg");before=native.copy()
    hidden=paint(root/k/"hidden.svg");restored=paint(root/k/"restored.svg")
    assert np.array_equal(native,restored),k+" restore"
    changed=(np.abs(native.astype("int16")-hidden.astype("int16")).max(axis=2)>1)
    assert not np.any(changed & ~inside), (k,"escaped quad")
    assert int(changed.sum())>140,(k,changed.sum())
    delta=np.abs(native.astype("int16")-source.astype("int16"))
    assert delta.mean()<0.5 and (delta.max(axis=2)>32).mean()<0.007, (k,delta.mean())
    assert np.array_equal(hidden[5:10,5:10],source[5:10,5:10]) and hidden[6,6,3]==255
    def centroid(path):
        v=paint(path)[:,:,3].astype(float)*inside;return float((v*xx).sum()/v.sum())
    steer=centroid(root/(k+"-east.svg"))-centroid(root/(k+"-west.svg"))
    assert steer>100,(k,steer)
    print(k,"changed",int(changed.sum()),"out-of-bounds",int((changed&~inside).sum()),"steer-dx",round(steer,2),"native MAE/255",round(float(delta.mean()),4),"exact restoration")
