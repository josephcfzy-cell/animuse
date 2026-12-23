"""Independent CPU pixel checks. No arbitrary files/images or procedural drawing reach the LLM."""
from pathlib import Path
from xml.etree import ElementTree as ET
import sys,json,numpy as np
from PIL import Image,ImageFilter
root,fixture,out=map(Path,sys.argv[1:])
sys.path.insert(0,str(root/'ArtPipelineTests'));from pixels import pixels
W,H=1600,900
def raster(node):return pixels(node,W,H).astype(np.int16)
def render(name):return raster(ET.parse(out/(name+'.svg')).getroot())
def d(a,b):return np.abs(a-b).max(axis=-1)
def padded(mask):return np.asarray(Image.fromarray((mask!=0).astype('uint8')*255).filter(ImageFilter.MaxFilter(3)))!=0
code=json.loads((fixture/'sheet.json').read_text())['svg']
def mask(name):
 el=next(x for x in ET.fromstring(code).iter() if x.get('id')==name);el.set('fill','#FFFFFF')
 t=ET.fromstring('<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="900" viewBox="0 0 1600 900"/>');t.append(el);return raster(t)[:,:,3]
clip=mask('face');fringe=mask('fringe');mic=mask('mic');occluded=(fringe==255)|(mic==255)
all_,off,plain,expected,changed,movedOff,silhouette,restored,deleted=map(render,['all','off','clean','expanded','edited','edited-off','edited-silhouette','restored','deleted'])
assert np.array_equal(off,plain),'hiding materials changed the original drawing'
assert np.array_equal(all_,restored),'restoring the target should restore all pixels, including lighting/textures'
def confined(a,b,support,label,minCount=2):
 v=d(a,b);assert not np.any((v>0)&(~padded(support)|occluded)),label+' painted onto fully occluding foreground or outside its target'
 n=int((v>8).sum());assert n>=minCount,(label,n);return n
newclip=silhouette[:,:,3]
# Only areas of the *edited* actual target may carry its material; positively test a prior support
# area that lost paint through the dragged geometry instead of relying on disjoint rectangles.
lost=(clip==255)&(~padded(newclip))&(~occluded)
origChange=d(all_,off)>8
assert (origChange&lost).sum()>800,'point edit did not cut enough previously illuminated pixels'
assert not np.any(d(changed,movedOff)[lost]),'stale copy of the mask after editing source points'
surfaces={k:confined(all_,render('hide-'+k),clip,k,30) for k in ['skin-key','gaze','mouth']}
newEffects={k:confined(changed,render('edited-hide-'+k),newclip,'edited '+k,0) for k in surfaces}
# A gaze retake must not alter lips or lighting and must change visible pixels where an eye was drawn.
gazeOff=render('hide-gaze');retake=render('retake')
assert np.array_equal(gazeOff,render('retake-hide-gaze')),'gaze-only retouch contaminated other geometry or shading'
gazeChange=d(retake,all_);nEyes=int((gazeChange>8).sum());assert nEyes>=12,'no visible eye movement'
assert not np.any((gazeChange>8)&occluded),'gaze showed through fringe'
y,x=np.where(gazeChange>8);assert x.min()>=223 and x.max()<=290 and y.min()>=276 and y.max()<=316,'retake escaped actual eye'
# No silhouette/opaque fringe drift from the portable native rendering. OCR/other model is not involved.
da=np.abs(all_-expected); valid=(clip==255)&(~occluded)
assert float(da[valid].mean())<=4.0 and (da.max(axis=2)>32).sum()<=max(100,int(valid.sum()*.01)),(float(da.mean()),float(da[valid].mean()))
# Use the actual native full-size export, not the middle of a 384 px review thumbnail:
# a broad penumbra must contain many distinct premultiplied colours away from face details.
strip=all_[337,187:334,:3]
assert len(np.unique(strip,axis=0))>=32,'continuous light collapsed into few bands'
jump=np.abs(np.diff(strip,axis=0)).max(axis=1);assert float(np.percentile(jump,95))<=8,'discontinuous shadow ramp'
# Deletion must remove light and feature paint. Use the original raw source without the face
# (but keep static fringe/mic and background). No paint from snapshot stencils should remain.
t=ET.fromstring('<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="900" viewBox="0 0 1600 900"/>')
t.append(ET.fromstring(json.loads((fixture/'back.json').read_text())['svg']));g=ET.fromstring(code)
g.remove(next(el for el in g if el.get('id')=='face'));t.append(g);noFace=raster(t)
assert not np.any(d(noFace,deleted)>8),'source deletion left a material, mask or altered sibling pixels'
result={'independentPixelsThreshold8':surfaces,'afterActualPointToolSqueeze':newEffects,'previouslyLitNowOutside':int((origChange&lost).sum()),'afterPointEditOutsideOrOccluded':0,'gazeOnlyPixels':nEyes,'skinScanlineUniqueRGB':int(len(np.unique(strip,axis=0))),'skinP95NeighborChannelJump8bit':float(np.percentile(jump,95)),'roundTripNativeVsSourceMAE8bit':float(da.mean()),'nativeVsSourceInsideMAE8bit':float(da[valid].mean()),'restoredExactly':True,'noResidualAfterSourceDeletion':True,'scope':'fresh routed model fixture, real CPU core/edit/reopen/export, not iOS Metal or aesthetic proof'}
(out/'metrics.json').write_text(json.dumps(result,indent=2));print(json.dumps(result,indent=2))
