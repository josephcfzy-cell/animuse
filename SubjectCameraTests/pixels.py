from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1]); w,h=320,180
def sample(name,frames):
    f=root/(name+'.html')
    _,svg,_=render.extract(f)
    return dict(render.frames(f,svg,w,h,1,frames))
base,tr=sample('Locked-off',[0,48,72]),sample('Ember-Comet',[0,48,72])
assert base[0]==tr[0] and base[72]==tr[72] and base[48]!=tr[48]
def pixels(blob,color):
    return [(i//4%w,i//4//w) for i in range(0,len(blob),4) if blob[i:i+4]==bytes(color)]
for color in ((43,147,252,255),(201,219,72,255)):
    pts=pixels(tr[48],color)
    assert len(pts)>100 and min(x for x,y in pts)>40 and max(x for x,y in pts)<280
    assert min(y for x,y in pts)>24 and max(y for x,y in pts)<156
rig=sample('Rig-camera',[0,24])
for f in [0,24]:
    pts=pixels(rig[f],(43,147,252,255))
    assert abs(sum(x for x,y in pts)/len(pts)-159.5)<1
print("PASS actual Node/librsvg decoded pixels keep both moving subjects inside the stated frame; camera fallback matches whole frames and skinned follow holds center.")
opened=sample('Open-Lens',[0,24]); stopped=sample('Stopped-Lens',[0,24])
def contrast(d,x):
    alphas=[d[(95*w+i)*4+3] for i in range(x,x+64)]
    return max(alphas)-min(alphas)
assert contrast(opened[0],48)>245 and contrast(opened[0],215)<35
assert contrast(opened[24],48)<35 and contrast(opened[24],215)>245
assert contrast(stopped[0],215)>95 and contrast(stopped[24],48)>95
print("PASS optical pixel evidence: focus racks between near and far charts and stopping down recovers contrast in the defocused chart.")
