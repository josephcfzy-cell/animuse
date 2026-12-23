"""Independent render check for the R11 Curver fixture and confirmed app requests.
Run with a standard CurverTests output directory, or a StudioChatTests R11 folder.
Uses the exported animation JS in Node and librsvg/Cairo, never source geometry.
"""
from pathlib import Path
import sys
import json
import zipfile
import numpy as np
from PIL import Image
root=Path(sys.argv[1]).resolve()
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render

def rgb(raw):
    return np.asarray(Image.frombytes("RGBA",(320,192),raw,"raw","BGRA").convert("RGB"))
def html_frames(name):
    f=root/(name+".html")
    _,svg,_=render.extract(f)
    return {i:rgb(raw) for i,raw in render.frames(f,svg,320,192,1,range(25))}
def bitmap(name,f):
    svg=(root/f"{name}-{f}.svg").read_text().replace("<defs>",'<g id="cam"></g><defs>')
    render.setup(svg,320,192)
    return rgb(render.frame('[0,{}]')[1])
def mask(frame):
    return (frame[:,:,0] > 120) | (frame[:,:,1] > 130)

def run():
    committed=(root/'Chat.html').is_file()
    names=['Chat','Panel'] if committed else ['Rest-Vector','Rest-Image']
    proof=Image.new("RGB",(320*5,192*2))
    samples={}
    for row,name in enumerate(names):
        with zipfile.ZipFile(root/(name+".animuse-pack")) as pack:
            assert pack.testzip() is None
            spec=json.loads(pack.read(next(f for f in pack.namelist() if f.endswith(('.animuse','.json')) and 'manifest' not in f)))
            layer=spec['layers'][0]
            curve=layer['curvers'][0]
            assert len(curve['keys'])==1
            assert curve['restPath']==curve['keys'][0]['controls']
            assert len(curve['restPath'])==3
            assert curve['dials'][0]['driver']==spec['bones'][0]['id']
            assert [s['angle'] for s in curve['dials'][0]['stops']]==[-60,60]
            assert [s['factors'][1] for s in curve['dials'][0]['stops']]==[.75,1.5]
        if committed:
            receipt=json.loads((root/(name+'-Receipt.json')).read_text())
            assert receipt['state']=='committed_in_document' and receipt['tools']==['curver_key','curver_dial','curver_dial','smart_driver','smart_driver','smart_driver']
        images = html_frames(name)
        centers=[]; widths=[]
        assert len(images)==25
        for f,frame in images.items():
            u=(f-12)/12
            expected_y=70+u*(24 if u<0 else 36)
            expected_thickness=16+u*(4 if u<0 else 8)
            m=mask(frame)
            y=np.flatnonzero(m[:,160])
            assert y.size>0,(name,f,'missing')
            measured=(y.min()+y.max()+1)/2
            assert abs(measured-expected_y)<=1.1,(name,f,'center',measured,expected_y)
            assert abs(y.size-expected_thickness)<=2,(name,f,'width',y.size,expected_thickness)
            centers.append(float(measured)); widths.append(int(y.size))
            samples[row,f]=m
            if f%6 == 0:
                proof.paste(Image.fromarray(frame),(320*(f//6),192*row))
                independent=bitmap(name,f)
                delta=np.count_nonzero(mask(independent)!=m)
                assert delta<=55,(name,f,'independent SVG pixels',delta)
        assert len(set(centers))==25
        print('PASS R11 OUTPUT',name,'25 HTML frames / 5 SVGs: centers',centers[::6],'widths',widths[::6])
    counts=[np.count_nonzero(samples[0,f]!=samples[1,f]) for f in range(25)]
    assert max(counts) <= (0 if committed else 320),counts
    proof.save(root/("R11-Approved.png" if committed else "R11-Ribbon.png"))
    print("PASS R11", "COMMITTED" if committed else "VISUAL", "50 exported player frames + 10 independent SVGs; 60px center travel, 12–24px thickness, max pair mask delta", max(counts))

if __name__=="__main__":
    run()
