"""Build a review strip from real, already exported SVG animation frames."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
from PIL import Image, ImageDraw
import render
d=Path(sys.argv[1]); w,h=320,180
proof=Image.new('RGB',(3*w+48,2*h+93),'#121720')
labels=ImageDraw.Draw(proof)
labels.text((14,15),'ANIMUSE  /  OPTICAL WITNESSES',fill='#d4ebf2')
items=[('Locked-off',48,'LOCKED CAMERA · F48'),('Ember-Comet',48,'TWO SUBJECTS · F48'),('Rig-camera',24,'BONE FOLLOW · F24'),
       ('Open-Lens',0,'F/1.4 · NEAR FOCUS'),('Open-Lens',24,'F/1.4 · FAR FOCUS'),('Stopped-Lens',24,'F/14 · FAR FOCUS')]
for i,(name,f,label) in enumerate(items):
    file=d/(name+'.html')
    _,svg,_=render.extract(file)
    _,raw=next(render.frames(file,svg,w,h,1,[f]))
    frame=Image.frombytes('RGBA',(w,h),raw,'raw','BGRA')
    if i>=3:
        frame=Image.alpha_composite(Image.new('RGBA',(w,h),'#21262b'),frame)
    x=14+(w+10)*(i%3); y=42+(h+31)*(i//3)
    proof.paste(frame.convert('RGB'), (x,y))
    labels.text((x,y+h+5),label.replace('·','/'),fill='#c5d1d9')
proof.save(d/'Optical-Witnesses.png',optimize=True)
