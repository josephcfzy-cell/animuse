"""Test actual exported JS and independently emitted static SVGs."""
from pathlib import Path
import sys
import numpy as np
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Examples"/"Cinema"))
import render
root = Path(sys.argv[1])
def rgb(raw,width=320):
    return np.asarray(Image.frombytes("RGBA",(width,192),raw,"raw","BGRA").convert("RGB"))
def html(name,width=320):
    f = root/(name+".html")
    _,svg,_ = render.extract(f)
    return {i:rgb(raw,width) for i,raw in render.frames(f,svg,width,192,1,range(25))}
def still(name,index):
    svg = (root/f"{name}-{index}.svg").read_text().replace("<defs>",'<g id="cam"></g><defs>')
    render.setup(svg,320,192)
    return rgb(render.frame('[0,{}]')[1])
def orange(im):
    return (im[:,:,0]>205) & (im[:,:,1]>120) & (im[:,:,2]<100)
def red(im):
    return (im[:,:,0]>165) & (im[:,:,1]<110) & (im[:,:,2]>100)
def check():
    paired = html("Tidal-Sails",640)
    for side,name in enumerate(("Cage-vector","Cage-image")):
        frames = html(name)
        assert len(frames) == 25 and len({im.tobytes() for im in frames.values()}) == 25
        for f,im in frames.items():
            t=f/24
            # Both pins are inside strongly colored artwork; the second one
            # was placed by splitting and independently rebinding a triangle.
            y,x = round(96-20*t),round(160+36*t)
            r,s = round(53+8*t),round(78-9*t)
            assert orange(im)[y-4:y+4,x-4:x+4].all(),(name,f,im[y,x])
            assert red(im)[r-1:r+1,s-1:s+1].all(),(name,f,im[r,s])
            if f >= 20: assert not orange(im)[96,160]
            tile = paired[f][:,side*320:(side+1)*320]
            assert np.count_nonzero(orange(tile)!=orange(im)) < 15,(name,f,"paired")
            if f in (0,12,24):
                static = still(name,f)
                assert np.count_nonzero(orange(static)!=orange(im)) < 15,(name,f,"static")
                assert np.count_nonzero(red(static)!=red(im)) < 12,(name,f,"static-red")
    board=Image.new("RGB",(640,576))
    for i,f in enumerate([0,12,24]): board.paste(Image.fromarray(paired[f]),(0,192*i))
    board.save(root/"Tidal-Sails-proof.png")
    print("PASS: JS + librsvg, 75 animation frames, 6 standalone SVGs, independently tracked pins on native vector and embedded PNG")
check()
for name in ("Quad-vector","Quad-image"):
    frames = html(name)
    assert len(frames) == 25
    for f,im in frames.items():
        width = 288-144*(f/24)
        y = round(24 + 144*width/(288+width))
        assert orange(im)[y-3:y+3,157:163].all(), (name,f,y)
        if f == 24:
            assert not orange(im)[96,160], (name,"piecewise affine instead of perspective")
        if f in (0,12,24):
            static = still(name,f)
            assert np.count_nonzero(orange(static) != orange(im)) < 15,(name,f)
print("PASS: 50 projective HTML frames + 6 SVGs: projected centres move to the exact diagonal intersection")
