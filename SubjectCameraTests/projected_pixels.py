"""Check the reopened project's actual SVG frames using independent optics.
Run on a fresh SubjectCameraTests output, or on StudioChatTests C08 evidence.
No browser or native-iOS rendering is implied."""
import json, sys, zipfile
from pathlib import Path
from PIL import Image, ImageDraw
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

root=Path(sys.argv[1])
def project(name):
    with zipfile.ZipFile(root/(name+'.animuse-pack')) as z:
        assert z.testzip() is None
        return json.loads(z.read('project.json'))
before,after=project('Before'),project('Follow')
cue,=after['camera'].pop('subjectCues')
assert before==after and cue['tracksDepth'] and cue['mode']=='frame'
assert cue['targets']==[before['layers'][i]['id'] for i in (0,3)]
assert [cue[k] for k in ('start','end','margin','lookAhead','smooth','blend')]==[.5,2.5,.15,.25,.125,0]
print('PASS C08 reopen: before/after packs differ only by the approved depth-aware camera cue; requested targets and timing verified.')
w,h=320,180
def play(name):
    path=root/(name+'.html')
    _,svg,data=render.extract(path)
    assert data['n']==73 and data['fps']==24 and (data['w'],data['h'])==(w,h)
    return dict(render.frames(path,svg,w,h,1,range(72)))
raw,follow=play('Before'),play('Follow')
assert len(raw)==len(follow)==72
assert all((raw[f]==follow[f]) == (f<12 or f>=60) for f in range(72))
worst=0.
def center(frame,color):
    data=np.frombuffer(frame,dtype='uint8').reshape(h,w,4)
    yy,xx=np.nonzero((data==color).all(axis=2))
    assert len(xx)>64 and xx.min()>=48 and xx.max()<272 and yy.min()>=27 and yy.max()<153
    return np.array([.5*(xx.min()+xx.max()+1),.5*(yy.min()+yy.max()+1)])
for f in range(12,60):
    t=f/24
    # Weights 2:0.5 come from the 10m reference divided by each depth.
    # Near left and far right are the two active horizontal constraints.
    delta=.5*min(.25,(59-f)/24)-.3*min(.125,(f-12)/24)
    x,y=99+56*(t+delta),78.2+8*(t+delta)
    z=112/max(2*(x-27-60*t),.5*(387+40*min(59/24,t+.25)-x))
    for sx,sy,k,c in [(40+60*t,74+8*t,2,(43,147,252,255)),(360+40*t,118+8*t,.5,(201,219,72,255))]:
        actual=center(follow[f],c)
        expected=np.array([160,90])+np.array([sx-x,sy-y])*z*k
        err=np.abs(actual-expected).max()
        assert err<.65,(f,actual,expected,err)
        worst=max(worst,err)
print(f'PASS C08 output: Node + librsvg / 72 frames, 24 outside the window bit-exact; 96/96 moving subjects within 15% margin; worst centre error {worst:.4f}px.')
strip=Image.new('RGB',(3*w+48,2*h+107),'#0B1522')
draw=ImageDraw.Draw(strip)
draw.text((12,10),'C08   /   ANIMUSE     5m    +    20m      /       24 fps', fill='#DBEEFF')
for r,(name,frames) in enumerate([('AUTHORED',raw),('PROJECTED FOLLOW',follow)]):
    for col,f in enumerate((12,36,59)):
        x,y=12+col*(w+12),38+r*(h+30)
        image=Image.frombytes('RGBA',(w,h),frames[f],'raw','BGRA')
        strip.paste(image,(x,y),image)
        draw.rectangle((x+48,y+27,x+271,y+152),outline='#657982')
        draw.text((x,y+h+4),f'{name}   F{f:02d}',fill='#C6DACC')
strip.save(root/'C08-camera.png')
# Reconstruct each preset independently. A changed zoom alone must not pass.
import math
for name,amount in [('handheld',.045),('impact',.11)]:
    take=project(name)
    row,=take['camera'].pop('subjectCues')
    assert take==before and row['motion']==name
    frames=play(name)
    worst=0.; moved=0
    for f in range(72):
        if not 12<=f<60:
            assert frames[f]==raw[f]
            continue
        t=f/24
        delta=.5*min(.25,(59-f)/24)-.3*min(.125,(f-12)/24)
        x,y=99+56*(t+delta),78.2+8*(t+delta)
        reserve=63*amount
        z=(112-reserve)/max(2*(x-27-60*t),.5*(387+40*min(59/24,t+.25)-x))
        q=t-.5; phase=2*math.pi*q
        env=min(1,(2-q)*7)
        if name=='handheld':
            wiggle=np.array([.68*math.sin(phase*1.31)+.32*math.sin(phase*3.83),.61*math.sin(phase*1.73)+.39*math.sin(phase*4.37)])
            wiggle*=min(1,q*7)*env
        else:
            wiggle=np.array([math.sin(phase*7.2),math.sin(phase*9.1)])*math.exp(-4*q)*env
        shift=wiggle*reserve
        if np.linalg.norm(shift)>.8: moved+=1
        for sx,sy,k,c in [(40+60*t,74+8*t,2,(43,147,252,255)),(360+40*t,118+8*t,.5,(201,219,72,255))]:
            actual=center(frames[f],c)
            expected=np.array([160,90])+np.array([sx-x,sy-y])*z*k-shift*k/2
            err=np.abs(actual-expected).max()
            assert err<.65,(name,f,actual,expected,err)
            worst=max(worst,err)
    assert moved>5
    print(f'PASS C08 {name}: 96/96 moving subjects within 15% gate; {moved} frames with >0.8px shift; worst centre error {worst:.4f}px.')
