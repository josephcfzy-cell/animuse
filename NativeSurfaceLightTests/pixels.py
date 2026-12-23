"""CPU pixel/orientation oracle for editable lighting fixtures, never production artwork."""
import importlib.util,sys
from pathlib import Path
from xml.etree import ElementTree as ET
import numpy as np
from PIL import Image,ImageFilter
here=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("art_pixels",here/"ArtPipelineTests"/"pixels.py")
a=importlib.util.module_from_spec(spec);spec.loader.exec_module(a)
root=Path(sys.argv[1])
def pixels(f):return a.pixels(ET.parse(f).getroot(),360,300)
for k in ["formWash","celPlanes","edgeSheen"]:
    s=[]
    for dr in ["right","left"]:
        tag=k+"-"+dr;f=root/tag
        src=pixels(root/(tag+".svg"));on=pixels(f/"reopened.svg");off=pixels(f/"hidden.svg")
        assert np.array_equal(on,pixels(f/"restored.svg")),k+" restore"
        delta=np.abs(on.astype(float)-off.astype(float)).max(axis=2)
        n=int((delta>8).sum())
        assert n>(1400 if k=="edgeSheen" else 20000),(tag,n)
        # Outside transparent object and the inside of the opaque foreground bar cannot change.
        outside=np.asarray(Image.fromarray((off[:,:,3]==0).astype("uint8")*255).filter(ImageFilter.MinFilter(5)))>0
        assert not (delta[outside]>1).any() and not (delta[16:289,186:198]>1).any() and not (delta[87:96,1:353]>1).any(),(tag,"leak")
        loss=np.abs(on.astype(float)-src.astype(float));assert loss.mean()<1 and (loss.max(axis=2)>32).mean()<.01,(tag,loss.mean())
        if k!="edgeSheen":
            # Compare protected, non-edge patches on two unobstructed sides of the matte.
            # The warm key should light whichever side the artist specified.
            right=on[118:177,254:290,2].mean();left=on[118:177,66:102,2].mean()
            s.append(right-left)
        else:
            yy,xx=np.indices(delta.shape); bright=np.maximum(0,on[:,:,2].astype(float)-off[:,:,2].astype(float))
            s.append(float((bright*xx).sum()/max(1,bright.sum())))
        print(tag,"changed",n,"outside/near-bar leakage 0","native/source MAE",round(loss.mean(),4))
    if k=="edgeSheen":assert s[0]-s[1]>120,(k,s)
    else:assert s[0]>30 and s[1]<-30,(k,s)
    print(k,"reversing light direction",s)
