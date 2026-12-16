#!/usr/bin/env python3
"""Persisted welded Bézier edge → actual curated CLI master delivery."""
import copy,json,subprocess,sys,uuid,zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'ReelRenderTests'))
import verify as base
cli,root=(Path(p).resolve() for p in sys.argv[1:])
root.mkdir()
shot=base.fixture(root,1,9)
with zipfile.ZipFile(shot) as z: doc=json.loads(z.read('project.json'))
doc['camera'].pop('exposure')
scene=copy.deepcopy(doc['layers'][0])
scene.update(id=str(uuid.UUID(int=43)),name='Linked painted curve',order=1)
for lane in ('x','y'): scene['anim'][lane].update(defaultValue=0,keys=[])
points=[(28,20),(88,20),(88,76),(28,76)]
bounds=dict(minX=28,minY=10,maxX=88,maxY=76)
scene['bounds']=bounds
stroke=dict(strokeWidth=0,opacity=1)
shapes=[dict(commands=[],fillHex='#FFD015',bucketRole='positive',**stroke)]
for i,(x,y) in enumerate(points):
    j=(i+1)%4
    q,r=points[j]
    tail=dict(x=q,y=r)
    segment=dict(line={'_0':tail}) if i else dict(cubic={'c1':dict(x=42,y=10),'c2':dict(x=68,y=10),'to':tail})
    # A transparent source rim is not a second paint fill.
    shapes.append(dict(commands=[dict(move={'_0':dict(x=x,y=y)}),segment],fillHex='#00000000',bucketRole='rim',
                       pointJunctions={'0':i+1,'1':j+1},**stroke))
scene['art']=dict(linkedShapesV1=shapes,bounds=bounds)
doc['layers'].append(scene)
doc['filmMaster']=dict(fps=29,sources=[],cuts=[dict(source=0,start=0,count=9,scene='Welded loop',
                     gain=0,lead=0,tail=0,fadeIn=0,fadeOut=0)])
with zipfile.ZipFile(shot,'w',compression=zipfile.ZIP_STORED) as z:z.writestr('project.json',json.dumps(doc))
out=root/'render'
p=subprocess.run([cli,'--master','--output',out,shot],capture_output=True,text=True,timeout=90)
base.check(p.returncode==0,(p.stdout,p.stderr))
movie=out/'Animuse-Master.mp4'
w,h=base.timing(movie,9,29)
raw=base.decode(movie,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
for frame in range(9):
    def probe(x,y):
        p=(frame*w*h+y*w+x)*3
        return raw[p:p+3]
    for xy in [(58,30),(58,16)]:
        r,g,b=probe(*xy)
        base.check(r>190 and g>150 and b<65,(frame,xy,r,g,b))
    r,g,b=probe(58,8)
    base.check(g>r+45 and g>b+45,(frame,r,g,b))
print('PASS curated ReelRender visual welded loop: 9 decoded frames, cubic bulge and interior color plus outside refusal on all frames.')
