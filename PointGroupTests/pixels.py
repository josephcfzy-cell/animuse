#!/usr/bin/env python3
"""Decode the production HTML/SVG implementation, not synthetic authored coordinates."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
source = Path(sys.argv[1])/'Point-Group.html'
_,svg,_ = render.extract(source)
frames = dict(render.frames(source,svg,480,272,1,[0,15,30,45]))
def pixel(f,x,y):
    i=4*(y*480+x)
    b,g,r,a=frames[f][i:i+4]
    return (r,g,b,a)
mint=(130,230,207,255); clear=(0,0,0,0)
assert pixel(0,219,130)==clear and pixel(30,219,130)==mint
assert pixel(0,72,86)==mint and pixel(30,72,86)==clear
assert pixel(45,72,86)==mint
assert all(pixel(f,410,200)==(216,104,152,255) for f in frames)
print('PASS raster: projected polygon, one-region restore, and unrelated shape identical')
