"""Reevaluate Animuse's actual self-contained HTML timeline and test raster output."""
import hashlib,sys
from pathlib import Path
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

root = Path(sys.argv[1])
def sequence(name,w,h,n):
    page=root/f'{name}.html'
    _,svg,data=render.extract(page)
    assert (data['w'],data['h'],data['fps'],data['n']) == (w,h,24,n+1)
    for f,pixels in render.frames(page,svg,w,h,1,range(n)):
        image = Image.frombytes('RGBA',(w,h),pixels,'raw','BGRA')
        yield f,image

for i,im in sequence('Selector-Probe',220,120,72):
    x = 42+5*min(i,24) if i<36 else 162-5*min(24,i-36)
    main = '#04EE24' if i<12 or 18<=i<36 else '#EC3188' if i<18 else '#163FEF' if i<60 else '#FF5512'
    ear = '#F4CF2A' if i<6 else '#B76323' if 6<=i<12 or 18<=i<36 else None
    for y,wanted in ((50,main),(75,ear)):
        actual = im.getpixel((x,y))
        expected = bytes.fromhex(wanted[1:]+'FF') if wanted else b'\0'*4
        assert bytes(actual)==expected,(i,y,actual,wanted)
        mask = [xx for xx in range(im.width) if im.getpixel((xx,y))[3]>180]
        assert (len(mask)==18 and min(mask)==x-9) if wanted else not mask
print("PASS selector: 72 frames, two independent scanlines and colors checked; no dormant pose leaked")

for i,im in sequence('Occlusion-Probe',220,120,72):
    box = im.getbbox()
    assert box and (box[3]>65) == (i<12), (i,box)
    if i in (0,24): assert im.getpixel((42 if i==0 else 162,50))[3]==255
print("PASS nested perspective: 72 frames; one-sided art swaps at F12; exact supplied endpoint positions")

headings, contacts, unique = 0,0,set()
for i,im in sequence('Harbor-Courier',640,360,132):
    unique.add(hashlib.sha256(im.tobytes()).digest())
    east=12<=i<60
    west=72<=i<120
    d = 1 if east else -1 if west else 0
    f = i-(12 if east else 72)
    x = 216+f*4 if east else 408-f*4 if west else (408 if 60<=i<72 else 216)
    # Heading from actual eye position/visibility, not bone labels.
    band=im.crop((x-40,125,x+40,165))
    lit=[j-40 for j in range(80) for y in range(40) if band.getpixel((j,y))[:3]==(69,246,213)]
    if d==0:
        assert min(lit)<-10 and max(lit)>10 and len(lit)>70,(i,lit)
    elif 21<=f<24:
        assert not lit,(i,lit)
    else:
        assert len(lit)>30 and min(v*d for v in lit)>10,(i,lit)
    headings+=1
    if d:
        anchor = (216 if east else 408)+d*(48*(f//12)+24)
        # At least one directly sampled planted sole pixel must be present,
        # regardless of which of the two legs is nearest the viewer.
        sole = {(199,137,92),(243,185,109)}
        scan = [im.getpixel((anchor+d*u,298))[:3] for u in range(-6,15)]
        assert sum(c in sole for c in scan)>15,(i,anchor,scan)
        contacts+=1
assert headings==132 and contacts==96 and len(unique)>=97
print("PASS Harbor Courier: 132 eye/direction probes + 96 planted sole scanlines,",len(unique),"different frames")
page=root/'Harbor-Courier.html'
_,svg,data=render.extract(page)
render.board(page,svg,data,root/'Harbor-Courier-Frames.png',1,[0,19,33,60,79,95])
