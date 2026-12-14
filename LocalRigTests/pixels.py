"""Pixel witnesses rendered from the exact editorial project exported to HTML."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
html=Path(sys.argv[1])/'Local-Pin.html'
_,svg,_=render.extract(html)
res=dict(render.frames(html,svg,300,180,1,[0,24]))
def pixel(f,x,y):
    i=4*(y*300+x)
    b,g,r,a=res[f][i:i+4]
    return r,g,b,a
assert pixel(0,72,80)==(82,220,190,255)
assert pixel(24,72,80)[3]==0 and pixel(24,72,110)==(82,220,190,255)
assert pixel(0,240,78)==pixel(24,240,78)==(177,128,239,255)
print("PASS exported HTML pixel witness: local deformation and unchanged distant art.")
def export(name):
    file=html.parent/(name+'.html')
    _,svg,_=render.extract(file)
    return dict(render.frames(file,svg,300,180,1,[0,24]))
def point(source,frame,x,y):
    idx=4*(y*300+x)
    b,g,r,a=source[frame][idx:idx+4]
    return r,g,b,a
two=export('Three-Witnesses')
assert point(two,0,72,80)==(82,220,190,255)
assert point(two,0,240,78)==(177,128,239,255)
assert point(two,24,72,80)[3]==point(two,24,240,78)[3]==0
assert point(two,24,72,110)==(82,220,190,255) and point(two,24,240,48)==(177,128,239,255)
q=export('Offset-Binding')
assert point(q,24,146,92)==(230,119,69,255)
assert point(q,0,146,92)[3]==0
print("PASS independent raster: two magnets move different artwork; the posed bind is exact on its specified frame.")
lag=export('Live-FK-Lag')
assert point(lag,0,169,107)==(103,216,191,255)
assert point(lag,24,123,119)==(103,216,191,255)
assert point(lag,24,169,107)[3]==0
print("PASS independent raster: inherited FK lag changes the actual layer pose without baking rotation keys.")
