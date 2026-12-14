"""Check live shared curves in actual approved project packs and exported players.
Uses Node + independent librsvg/Cairo, not the Swift evaluator or source pixels.
Pass CurverTests output, or StudioChatTests' ANIMUSE_STAGE11_EVIDENCE/R11-Shared.
"""
import json
from pathlib import Path
import sys
import zipfile
import numpy as np
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render

W,H=320,384
root=Path(sys.argv[1]).resolve()

def rgb(data):
    return np.asarray(Image.frombytes('RGBA',(W,H),data,'raw','BGRA').convert('RGB'))

def solid(img):
    return (img[:,:,0]>120) | (img[:,:,1]>128)

def measure(img,f,local):
    m=solid(img)
    u=(f-12)/12
    centers=[]
    for row in range(3):
        y=np.flatnonzero(m[row*128:(row+1)*128,160])
        movement=0 if local and row<2 and u>0 else u
        target=70+movement*(24 if movement<0 else 36)
        thickness=16+movement*(4 if movement<0 else 8)
        assert y.size and y[-1]-y[0]+1==y.size,(local,row,f,'empty or fragmented',y)
        center=(int(y.min())+int(y.max())+1)/2
        assert abs(center-target)<=1.1,(local,row,f,center,target)
        assert abs(y.size-thickness)<=2,(local,row,f,y.size,thickness)
        pixel=img[row*128+int(center),160,:]
        color=np.array([[244,199,89],[70,236,193],[239,119,172]][row])
        assert max(abs(color-pixel))<=4,(local,row,f,pixel)
        centers.append(center)
    return centers

def check(root,name,local,controller):
    with zipfile.ZipFile(root/(name+'.animuse-pack')) as pack:
        assert pack.testzip() is None
        spec=json.loads(pack.read(next(f for f in pack.namelist() if f.endswith(('.animuse','.json')) and 'manifest' not in f)))
        c=[l['curvers'][-1] for l in spec['layers']]
        assert len(c)==3 and c[0]['sharedID'] and c[0]==c[1]
        assert c[0]['restPath']==c[0]['keys'][0]['controls']
        assert c[0]['dials'][0]['driver']==spec['bones'][0]['id']
        if local:
            assert c[2].get('sharedID') is None and len(c[0]['dials'][0]['stops'])==1
        else:
            assert c[0]==c[2]
        assert [s['angle'] for s in c[2]['dials'][0]['stops']]==[-60,60]
    if controller:
        receipt=json.loads((root/(name+'-Receipt.json')).read_text())
        assert receipt['state']=='committed_in_document'
        verbs=['curver_link','curver_dial'] if local else ['curver_key','curver_link','curver_link','curver_dial','curver_dial','smart_driver','smart_driver','smart_driver']
        assert receipt['tools']==verbs
    player=root/(name+'.html')
    _,svg,_=render.extract(player)
    pictures={i:rgb(frame) for i,frame in render.frames(player,svg,W,H,1,range(25))}
    assert len(pictures)==25
    samples=[measure(pictures[i],i,local) for i in range(25)]
    assert len(set(c[2] for c in samples))==25 and samples[24]==([70,70,106] if local else [106,106,106])
    proof=Image.new('RGB',(W*5,H))
    for i in [0,6,12,18,24]:
        svg=(root/f"{name}-{i}.svg").read_text().replace('<defs>','<g id="cam"></g><defs>')
        render.setup(svg,W,H)
        independent=rgb(render.frame('[0,{}]')[1])
        measure(independent,i,local)
        delta=np.count_nonzero(solid(independent)!=solid(pictures[i]))
        assert delta<=140,(name,i,delta)
        proof.paste(Image.fromarray(pictures[i]),(W*(i//6),0))
    proof.save(root/f'{name}-Pixels.png')
    print('PASS R11 SHARED OUTPUT',name,'25 HTML + 5 SVG frames; vector/PNG/vector centers (relative px)',samples[0],samples[12],samples[-1])
    return pictures

def run():
    controller=(root/'Chat.html').is_file()
    for state in [False,True]:
        suffix='Local' if state else ''
        names=['Chat'+suffix,'Panel'+suffix] if controller else [suffix or 'Shared']
        seq=[check(root,k,state,controller) for k in names]
        if controller:
            for f in range(25):
                assert np.array_equal(seq[0][f],seq[1][f]),(f,'chat and panel differ')
    print('PASS R11 SHARED','CONTROLLERS: 100 HTML + 20 SVGs' if controller else 'NATIVE DATA: 50 HTML + 10 SVGs',
          'shared travel 60px, detached result retains 36px positive stop independently')
if __name__=='__main__':
    run()
