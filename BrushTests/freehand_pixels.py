"""Compare editable D08 geometry to real HTML and standalone SVG raster results."""
from pathlib import Path
from xml.etree import ElementTree as ET
import json,sys,zipfile
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples/Cinema'))
import render
d=Path(sys.argv[1])
def decode(raw):
    rgba=Image.frombytes('RGBa',(512,384),raw,'raw','BGRa').convert('RGBA')
    return rgba
def html(path):
    _,g,data=render.extract(path)
    return decode(dict(render.frames(path,g,512,384,1,[0]))[0])
def svg(path):
    e=ET.fromstring(path.read_bytes())
    cam=ET.Element('{http://www.w3.org/2000/svg}g',id='cam'); cam[:]=list(e); e[:]=[cam]
    render.setup(ET.tostring(e),512,384)
    return decode(render.frame('[0,{}]')[1])
def widths(img):
    return [sum(img.getpixel((x,y))[3]>=127 for y in range(70,150)) for x in (60,132,226,324,399)]
expected=((11,15),(11,15),(38,42),(16,21),(16,21))
def check(img):
    values=widths(img)
    assert all(a<=v<=b for v,(a,b) in zip(values,expected)),values
    assert img.getpixel((226,110))==(69,122,252,255)
    return values
for name in ('Chat','Panel'):
    with zipfile.ZipFile(d/(name+'.animuse-pack')) as z:
        assert z.testzip() is None
        p=json.loads(z.read('project.json'))
    ink=p['layers'][0]['art']['shapes'][0]['ink']
    ws=[s['width'] for s in ink['stops']]
    assert len(ws)==5 and ws[2]==40 and ws[0]<ws[-1]<ws[2]
    receipt=json.loads((d/(name+'.receipt.json')).read_text())
    assert receipt['tools']==['vector_brush'] and not receipt['providerVerified']
    web=html(d/(name+'.html')); still=svg(d/(name+'.svg'))
    a,b=check(web),check(still)
    assert all(abs(i-j)<=1 for i,j in zip(a,b))
    if len(sys.argv)>2:
        ref=html(Path(sys.argv[2])/'Freehand-Pressure.html')
        assert ref.tobytes()==web.tobytes()
    print(f'PASS D08 {name} pixels: HTML {a}; SVG {b}; real accepted/reopened pack and editable five-stop curve.')
