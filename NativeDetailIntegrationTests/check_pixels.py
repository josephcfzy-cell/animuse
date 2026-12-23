"""Independent tests; this file measures finished artwork and never feeds coordinates or SVG to a model or engine."""
from __future__ import annotations
from pathlib import Path
from xml.etree import ElementTree as ET
import json, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

root,fix,out=map(Path,sys.argv[1:4])
sys.path.insert(0,str(root/'ArtPipelineTests'))
from pixels import pixels
W,H=1600,900
def raster(name):
    return pixels(ET.parse(out/(name+'.svg')).getroot(),W,H)
def dilated_mask(poly):
    canvas=Image.new('L',(W,H))
    ImageDraw.Draw(canvas).polygon([tuple(v) for v in poly],fill=255)
    return np.array(canvas.filter(ImageFilter.MaxFilter(5)))!=0
def boxes(g):
    recipes=json.loads((fix/(g+'.json')).read_text())
    if g=='ink':
        def corners(x,y,w,h):return [[x,y],[x+w,y],[x+w,y+h],[x,y+h]]
        return {r['id']:dilated_mask(corners(*r['region'])) for r in recipes['characterDetails']}
    return {r['id']:dilated_mask(r['quad']) for r in recipes['environmentDetails']}
def delta(a,b): return np.abs(a.astype(np.int16)-b.astype(np.int16))

full,expanded,legacy,ink,env,hidden,restored,retake=map(raster,('original','expanded','legacy','ink-only','river-only','edit-hidden','edit-restored','retake'))
def verify(g,p):
    masks=boxes(g);on=(p[:,:,3]>0);opaque=(p[:,:,3]>8)
    coverage={i:int((opaque&m).sum()) for i,m in masks.items()}
    assert all(v>=15 for v in coverage.values()),f'empty or practically invisible {g}: {coverage}'
    outside=int((on & ~np.logical_or.reduce(list(masks.values()))).sum())
    assert outside==0,f'{g} bleeds {outside} visible pixels outside all declared envelopes'
    return masks,coverage
ic,iv=verify('ink',ink);ec,ev=verify('river',env)
for rid,mask in (ic|ec).items():
    isolated=raster('single-'+rid)
    assert int((isolated[:,:,3]>8).sum())>=15, 'empty single recipe '+rid
    assert not np.any(isolated[:,:,3][~mask]), 'single recipe crosses its own envelope: '+rid
water=ec['ferry-water']
assert np.array_equal(full,restored), 'hide+restore changed frame'
with_delta=delta(full,legacy).max(axis=2)>8
changed=delta(full,retake).max(axis=2)>8
edit=delta(full,hidden).max(axis=2)>8
assert with_delta.sum()>=500 and changed.sum()>=40 and edit.sum()>=40, 'vacuous visible native output'
assert not np.any(changed & ~water) and not np.any(edit & ~water), 'retake or visible group edit touched unrelated regions'
assert not np.any(delta(full,retake)[~water]) and not np.any(delta(full,hidden)[~water]), 'unrelated pixel drift'
d=delta(full,expanded)
assert d.mean()<=1.5 and (d.max(axis=2)>32).mean()<=0.015, 'native export differs materially from expanded original'
# Prevent sparse details from passing a full-canvas-only fidelity metric.
for i,mask in (ic|ec).items():
    fore=mask & ((full[:,:,3]>8)|(expanded[:,:,3]>8))
    assert fore.any() and d[fore].mean()<=12, f'local fidelity {i}: {d[fore].mean()}'
receipt={'coverage_alpha_gt8':iv|ev,'new_pixels_vs_legacy':int(with_delta.sum()),'one_recipe_retouched_pixels':int(changed.sum()),'one_recipe_hidden_pixels':int(edit.sum()),'restored_pixel_identical':True,'outside_two_pixel_tolerance':0,'unrelated_retake_pixels':0,'expanded_vs_native_MAE_0_to_255':float(d.mean()),'scope':'core + editor document persistence + independent CPU pixel oracle, not Metal/iPhone/provider/aesthetic proof'}
(out/'metrics.json').write_text(json.dumps(receipt,indent=2))
print(json.dumps(receipt,indent=2))
