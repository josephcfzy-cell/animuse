"""Read-only geometric/paint oracle. Does not generate artwork requested of the model."""
import sys
from pathlib import Path
from xml.etree import ElementTree as ET
import numpy as np
from PIL import Image, ImageFilter
root,out=map(Path,sys.argv[1:3]);sys.path.insert(0,str(root/'ArtPipelineTests'))
from pixels import pixels
W,H=1600,900
def read(name):
    return pixels(ET.parse(out/(name+'.svg')).getroot(),W,H)
def delta(a,b):
    return np.abs(a.astype(np.int16)-b.astype(np.int16))
source,native,clean,repair,rclean,nopost=map(read,('source','native','clean','retake','retake-clean','without-post'))
d=delta(native,source)
assert d.mean()<1 and np.mean(d.max(axis=2)>32)<.002, ('native vs source',d.mean())
# Artist's actual silhouette occupancy from the *unchanged base*; do not use the engine's generated mask.
def shell_for(name):
    tree=ET.parse(out/(name+'.svg')).getroot()
    surf=next(x for x in tree.iter() if x.get('id')=='shell')
    svg=ET.Element('{http://www.w3.org/2000/svg}svg',dict(tree.attrib));svg.append(surf)
    return pixels(svg,W,H)[:,:,3]>0
shell=shell_for('source'); clip_area=np.array(Image.fromarray(shell.astype('uint8')*255).filter(ImageFilter.MaxFilter(3)))!=0
change=delta(clean,native).max(axis=2)>4
without_loose=change.copy();without_loose[82:108,787:805]=False
assert int(without_loose.sum())>50000 and not np.any(without_loose&~clip_area), 'missing paint or clipping leaks outside source shape'
# Unchanged foreground post high in frame, across the material, and below it. Exclude AA at its boundary.
assert np.array_equal(native[58:440,421:473],clean[58:440,421:473]), 'binding painted over later opaque sibling'
assert np.max(delta(nopost,native)[160:220,423:470])>100, 'test did not actually cover material with post'
# Transformed later literal group also occludes an intersecting material.
assert np.array_equal(native[293:308,230:245],clean[293:308,230:245]), 'interleaving over transformed foreground'
assert np.array_equal(native[:,770:784],clean[:,770:784]), 'unbound drift outside user region'
assert np.max(delta(native[83:106,789:803],clean[83:106,789:803]))>8,'unbound mark missing'
changed=delta(repair,native).max(axis=2)>5
assert changed.sum()>3000 and not np.any(changed[:245]) and not np.any(changed[:,478:]),'source geometry change nonlocal/ineffective'
# A sample that crosses the newly inset curved silhouette loses both base and material.
allowed=(rclean[:,:,3]>0)
assert not np.any((repair[:,:,3]>0) & ~np.array(Image.fromarray(allowed.astype('uint8')*255).filter(ImageFilter.MaxFilter(3))).astype(bool) & ~((np.indices((H,W))[1]>=787)&(np.indices((H,W))[1]<=804))), 'retake material left original boundary'
print('Native clipped paint: %d changed pixels; contour edit: %d; occluder interior identical; outline leakage outside 1px AA: 0; source/native channel MAE %.6f.'%(without_loose.sum(),changed.sum(),d.mean()))
