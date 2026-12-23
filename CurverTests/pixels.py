"""Reopen native project exports and measure the displayed HTML/SVG with the real exported JS runtime and librsvg/Cairo."""
import os,sys,io,shutil
from pathlib import Path
import numpy as np
from PIL import Image

root=Path(sys.argv[1]).resolve()
errors=[]
samples={}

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
def run():
    def bitmask(image):
        return (image[:,:,0]>120) | (image[:,:,1]>130)
    for name in ['vector','stencil','image']:
        images=html_frames(name)
        for f in range(25):
            im=images[f]
            samples[name,f]=im
            m=bitmask(im)
            y=np.where(m[:,160])[0]
            assert y.size>0,(name,f,'missing')
            # Independent predictions: 62px vertical travel, 16px to 28px.
            assert abs((y.min()+y.max()+1)/2 - (110-62*f/24))<=1.2,(name,f,y)
            assert abs(y.size - (16+12*f/24))<=2.1,(name,f,y.size)
            assert 5<m[:,32].sum()<=20 and 5<m[:,287].sum()<=20,(name,f,m[:,32].sum(),m[:,287].sum())
            if name=='stencil':
                assert np.count_nonzero(m!=bitmask(samples['vector',f]))<35
                assert im[y[len(y)//2],160,1]>215
            if name=='image':
                assert np.count_nonzero(m!=bitmask(samples['vector',f])) < 175,(name,f,np.count_nonzero(m!=bitmask(samples['vector',f])))
                assert (im[:,63,0]>180).sum()>=10 and (im[:,260,1]>190).sum()>=10
        assert len({samples[name,i].tobytes() for i in range(25)})==25
        for f in [0,12,24]:
            im=bitmap(name,f)
            assert np.count_nonzero(bitmask(im)!=bitmask(samples[name,f]))<50,(name,f)
    proof=Image.new('RGB',(320*3,192*3))
    for x,f in enumerate([0,12,24]):
        for y,n in enumerate(['vector','stencil','image']):proof.paste(Image.fromarray(samples[n,f]),(320*x,192*y))
    proof.save(root/"Curver-checks.png")
    assert not errors,errors
    print("PASS Node + librsvg","75 interactive HTML frames and 9 standalone SVGs: motion / width / warped mask / UV / fill")

if __name__=="__main__":
    run()
