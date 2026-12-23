"""Measure actual imported/exported animation projects, not screenshots of invented samples."""
import json,sys
import numpy as np
from pathlib import Path
from xml.etree import ElementTree as ET
from PIL import Image,ImageFilter
root,fixtures,result=map(Path,sys.argv[1:])
sys.path.insert(0,str(root/'ArtPipelineTests'))
from pixels import pixels
W,H=1600,900
def raster(obj):
    return pixels(obj,W,H).astype(np.int16)
def rendered(n):
    return raster(ET.parse(result/(n+'.svg')).getroot())
def diff(a,b): return np.abs(a-b).max(axis=-1)
# Independent oracle from the *literal* source outline. The mask is neither read from
# Animuse's generated clipPath nor reconstructed from its editable layer coordinates.
def mask(id):
    owner=ET.fromstring(json.loads((fixtures/'sheet.json').read_text())['svg'])
    t=next(x for x in owner.iter() if x.get('id')==id);t.attrib['fill']='#FFFFFF'
    s=ET.fromstring('<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="900" viewBox="0 0 1600 900"/>')
    s.append(t)
    return raster(s)[:,:,3]
target,strap,knot=mask('jacket'),mask('strap'),mask('knot')
# A single antialiasing pixel on boundaries is not evidence of ink bleeding into another object.
padded=np.array(Image.fromarray((target>0).astype('uint8')*255).filter(ImageFilter.MaxFilter(3)))>0
inside=(target==255)&(strap==0)&(knot==0)
opaque=(strap==255)|(knot==255)
full,actual_off,base,expanded,plain,raw,retake,unlit=map(rendered,['actual','all-off','literal-native','expanded','literal-source','unbound-control','retake','retake-light-off'])
assert np.abs(plain-base).mean()<=0.05 and np.abs(plain-base)[inside].mean()<=0.5,'literal reference drift'
assert not diff(actual_off,base).any(),'independent hide-all did not restore literal contours'
def confined(delta,tag,minimum=12):
    bad=(delta>0) & (~padded|opaque)
    assert not bad.any(),f'{tag} leaked {bad.sum()} pixels into foreground or outside authored shape'
    n=int(((delta>8)&inside).sum());assert n>=minimum,f'{tag} vacuous: only {n} pixels'
    return n
controls=diff(raw,base)>8
assert (controls&~padded).sum()>10 and (controls&opaque).sum()>10,'no adversarial crossing by the native control'
changed=confined(diff(full,base),'all details',350)
pieces={i:confined(diff(full,rendered('hide-'+i)),i) for i in ['thread','fiber','relief']}
retouched=confined(diff(full,retake),'light retake',200)
assert not diff(unlit,rendered('hide-relief')).any(),'retaking one light changed the literal art or other bound details'
delta=np.abs(full-expanded)
assert delta.mean()<=0.25 and delta[inside].mean()<=3.0 and (delta.max(axis=2)>32).sum()<int(inside.sum()*0.015),'native mask or gradients materially disagree with expanded SVG'
m={'actualDifferenceOver8':changed,'visibleWhenToggledOver8':pieces,'retakeOver8':retouched,'forbiddenPixels':0,'positiveControlLeaksOutside':int((controls&~padded).sum()),'positiveControlLeaksOnForeground':int((controls&opaque).sum()),'scannedOpaqueNestedForegroundPixels':int((knot==255).sum()),'restoreIdentical':True,'retakeOnlyLight':True,'MAE8bitOnUnobstructedSurface':float(delta[inside].mean()),'nativeVsSourceMAE8bit':float(delta.mean()),'scope':'actual Linux Swift core, editable native project reopen + independent CPU SVG rendering; fixture, not artwork or iPhone/Metal/UI proof'}
(result/'metrics.json').write_text(json.dumps(m,indent=2));print(json.dumps(m,indent=2))
