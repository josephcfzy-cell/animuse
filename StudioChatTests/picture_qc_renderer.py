#!/usr/bin/env python3
"""Render only the trusted Swift-generated test project, not arbitrary HTML."""
import hashlib
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw
sys.path.insert(0,str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

def run(directory):
    source = directory / 'Source.html'
    _, svg, data = render.extract(source)
    assert (data['w'],data['h']) == (160,90)
    board = Image.new('RGB',(4*170+10,3*119+10),'#0D1928')
    draw = ImageDraw.Draw(board)
    gallery = [0,11,12,23,24,25,26,28,30,32,36,47]
    log = []
    with (directory/'stream.bgra').open('wb') as writer:
        for index,pixels in render.frames(source,svg,160,90,1,range(48)):
            assert index == len(log) and len(pixels) == 160*90*4
            frame = Image.frombytes('RGBA',(160,90),pixels,'raw','BGRA')
            probe = frame.getpixel((4,4))
            log.append(dict(frame=index,rgba=probe,sha256=hashlib.sha256(pixels).hexdigest()))
            if index in gallery:
                place = gallery.index(index)
                x,y = 10+170*(place%4),10+119*(place//4)
                for xx in range(0,160,10):
                    for yy in range(0,90,10):
                        grey = '#394655' if ((xx+yy)//10)%2 else '#596673'
                        draw.rectangle((x+xx,y+yy,x+xx+9,y+yy+9),fill=grey)
                board.paste(frame,(x,y),frame.getchannel('A'))
                draw.text((x,y+93),f'F{index:02d}  {index / 24:.3f}s',fill='#EFF4FE')
            writer.write(pixels)
    board.save(directory/'Contact.png')
    (directory/'Decoded.json').write_text(json.dumps(log,indent=2))
    assert len(log)==48
    assert log[0]['sha256']==log[11]['sha256']!=log[12]['sha256']
    assert log[23]['sha256']==log[25]['sha256']!=log[24]['sha256']
    assert log[24]['rgba']==(255,255,255,255)
    assert log[26]['rgba']==log[27]['rgba']==(0,0,0,255)
    assert log[30]['rgba']==log[31]['rgba']==(0,0,0,0)
    assert log[35]['sha256']==log[36]['sha256']!=log[47]['sha256']
    print('PictureQC renderer: 48 distinct sample times, planned cut + flash + blackout + clear + missed cut + moving sun')
if __name__=='__main__':
    run(Path(sys.argv[1]))
