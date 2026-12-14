"""Independent four-channel interpolation oracle vs. real exported JS, SVG and raster pixels."""
import sys
from pathlib import Path
from PIL import Image, ImageDraw
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

folder = Path(sys.argv[1])
colors = [(255,177,81,255),(88,234,246,255)]
channels = [[54,132,286,480,586],[165,137,107,98,130],[575,428,351,206,76],[203,210,250,217,181]]
def sample(values, t, edited):
    times = [0,1.25,2,2.75,4] if edited else [0,1,2,3,4]
    v = [x + (10 if edited and 0<i<4 else 0) for i,x in enumerate(values)]
    i = next(j for j in range(4) if times[j+1] >= t)
    u = (t-times[i]) / (times[i+1]-times[i])
    if edited and i>0:
        u = u*u*(3-2*u)
    return v[i] + (v[i+1]-v[i])*u

board = Image.new("RGB",(1304,802),"#080F1D")
draw = ImageDraw.Draw(board)
count = 0
for row, name in enumerate(["Before","Orbit"]):
    html = folder / (name+".html")
    _, svg, data = render.extract(html)
    assert (data['w'],data['h'],data['n']) == (640,360,49)
    for index, raw in render.frames(html,svg,640,360,1,list(range(48))):
        image = Image.frombytes('RGBA',(640,360),raw,'raw','BGRA')
        t = index/12
        for slot,color in enumerate(colors):
            x,y = [sample(c,t,row==1) for c in channels[2*slot:2*slot+2]]
            actual = image.getpixel((round(x),round(y)))
            assert actual == color,(name,index,x,y,actual,color)
            assert image.getpixel((round(x)+11,round(y))) != color
            assert image.getpixel((round(x),round(y)+11)) != color
            count += 1
        if index in (16,32):
            x,y = (index//16-1)*648+8,row*398+6
            board.paste(image,(x,y))
            draw.text((x+5,y+365),f"{'EDITED' if row else 'ORIGINAL'}   /   F{index:02d}   /   {t:.3f}s",fill="#E9F4FF")
assert count == 192
board.save(folder/"Orbit.png")
print("PASS CurveStudio pixels: 96 exported-runtime frames, 192 independent marker centre and perimeter checks.")
