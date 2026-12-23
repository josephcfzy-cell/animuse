"""Independent CPU decoded line-width checks. Not a Metal/iOS execution."""
from pathlib import Path
import sys
from xml.etree import ElementTree as E
import numpy as np
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"ArtPipelineTests"))
from pixels import pixels
root=Path(sys.argv[1])
def raster(name):
    svg=E.parse(root/(name+'.svg')).getroot()
    w,h=[int(float(svg.attrib[k])) for k in ('width','height')]
    x=pixels(svg,w,h)
    alpha=x[:,:,3:4].astype(float)
    rgb=np.rint(np.clip(x[:,:,:3][:,:,::-1]*255.0/np.maximum(alpha,1),0,255)).astype(np.uint8)
    Image.fromarray(np.concatenate((rgb,x[:,:,3:4]),axis=2)).save(root/(name+'.png'))
    return x
x=raster('taper')
def width(col):return int(np.count_nonzero(x[12:51,col,3]>=128))
got=[width(c) for c in [18,44,72,99,128,156,184,212,238]]
for v,expected in zip(got,[0,6,12,18,24,18,12,6,0]): assert abs(v-expected)<=1,(got,expected)
assert x[114:123,33:35,3].max()>150, "short zero-ended segment lost its intermediate peak"
assert not x[114:124,50:100,3].any(),"subpath jump inked"
assert x[58:75,65:85,3].max()>200,"quadratic flattened"
print('PASS pressures decoded across 9 sections at y=32: ',got)
if (root/'before.svg').is_file():
    a,b=raster('before'),raster('after')
    delta=np.max(np.abs(a.astype(np.int16)-b.astype(np.int16)),axis=2)
    yy,xx=np.nonzero(delta>0)
    print('PASS private-art pixel bounds:',(xx.min(),yy.min(),xx.max()+1,yy.max()+1),'changed:',xx.size,'max delta:',int(delta.max()))
    assert xx.size>0
    # A comparison is not substituted for the originals. Exact pixels, same
    # crop/scale, nearest-neighbour so screenshot smoothing cannot fake a taper.
    from PIL import ImageDraw, ImageFont
    margin=18
    bounds=(max(0,int(xx.min())-margin),max(0,int(yy.min())-margin),
            min(a.shape[1],int(xx.max()+1)+margin),min(a.shape[0],int(yy.max()+1)+margin))
    imgs=[Image.open(root/(name+'.png')).convert('RGB').crop(bounds) for name in ('before','after')]
    rw,rh=imgs[0].size
    scale=max(1,min(3,1000//rw))
    rw*=scale;rh*=scale
    board=Image.new('RGB',(rw,rh*2+68),(28,30,37))
    draw=ImageDraw.Draw(board)
    for i,(im,title) in enumerate(zip(imgs,['01   ORIGINAL INK','02   VARIABLE-PRESSURE BEZIER INK'])):
        y=i*(34+rh);draw.text((10,y+9),title,fill=(245,230,200),font=ImageFont.load_default())
        board.paste(im.resize((rw,rh),Image.Resampling.NEAREST),(0,y+34))
    board.save(root/'comparison.png')
