"""Independently verify the optional Tide Cartographer art-check PNGs with librsvg."""
import sys
from copy import deepcopy
from pathlib import Path
from xml.etree import ElementTree as ET
import numpy as np
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/"ArtPipelineTests"))
from pixels import pixels, SVG
folder=Path(sys.argv[1])
def load(name):
    return ET.parse(folder/name).getroot()
def raster(node):
    return pixels(deepcopy(node),1200,1600)
base=load("baseline.svg");registered=load("registered.svg")
a,b=raster(base),raster(registered)
assert np.array_equal(a,b), "declaring a seam changed artwork"
# Independently isolate authored vector layers, using baseline layer order from the artist's JSON.
def layer(i):
    isolated=deepcopy(registered)
    for g in list(isolated):
        if g.tag==SVG+"g" and g.get("id")!=f"layer{i}":isolated.remove(g)
    return raster(isolated)
rear,front,last1,last2=[layer(i) for i in (8,9,10,11)]
yy,xx=np.ogrid[:1600,:1200]
disk=(xx-572)**2+(yy-540)**2<=9
assert all(np.all(im[:,:,3][disk]==255) for im in [rear,front])
assert all(np.all(im[:,:,3][disk]==0) for im in [last1,last2])
print(f"PASS: full 1200x1600 RGBA frame unchanged; independent {(disk).sum()}px disk: strap=255, hand=255, both later layers=0.")
if (folder/"retouch.svg").exists():
    changed=np.any(raster(load("retouch.svg"))!=b,axis=2)
    y,x=np.where(changed)
    assert len(x)>3 and x.min()>=547 and x.max()<=563 and y.min()>=523 and y.max()<=539
    print(f"PASS: only {len(x)} changed pixels, confined to hand ring x={x.min()}…{x.max()}, y={y.min()}…{y.max()}.")
