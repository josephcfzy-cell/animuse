"""Independent source-only RGB/HSV and pressure-ramp reference, not a Swift test."""
from pathlib import Path
import colorsys
import math
import random
import json
import re

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

def hsv(color):
    return colorsys.rgb_to_hsv(*(v/255 for v in bytes.fromhex(color[1:])))

def rounded(value):
    return math.copysign(math.floor(abs(value)+0.5),value)

def delta(base, target):
    a, b, c = hsv(base)
    d, e, f = hsv(target)
    angle = (d-a)*360 if e else 0
    if angle > 180: angle -= 360
    if angle < -180: angle += 360
    return tuple(int(rounded(x)) for x in (angle,100*(e-b) if f else 0,100*(f-c)))

def paint(base, change, force):
    h,s,v = hsv(base)
    dh,ds,dv = change
    clamp = lambda n: min(1,max(0,n))
    rgb = colorsys.hsv_to_rgb((h+dh*force/360)%1,clamp(s+ds*force/100),clamp(v+dv*force/100))
    return '#'+bytes(math.floor(x*255+0.5+1e-10) for x in rgb).hex().upper()

def plate(base, change, pressure):
    alpha = math.floor((20+80*pressure)*255/100+0.5)
    return paint(base,change,pressure)+('' if alpha == 255 else '%02X'%alpha)

def check():
    target = delta('#FF0000','#00FF00')
    assert target == (120,0,0)
    ui = read('Animuse/UI/InkStrokeControls.swift')
    core = read('Animuse/Core/VectorPointAnimation.swift')
    wire = read('Animuse/App/StudioToolSession.swift')
    host = read('StudioChatTests/AnimationAgent33.swift')
    routes = read('Animuse/AI/StudioDirector.swift')
    brush = read('BrushTests/Freehand.swift')
    assert '.primary(rgb)' in ui and '.full(rgb)' in ui
    assert 'source:next,drift:before.drift' in core
    assert 'pressure?.pigment = pigment' in core and 'explicit.contains($0)' in core
    assert 'case "主色": choice = .primary' in routes and 'case "满压色": choice = .full' in routes
    assert 'result["pressure_full_rgb"] = tone.fullRGB' in wire
    assert 'if preview || requiresSwatchApproval' in wire or '|| requiresSwatchApproval ||' in wire
    assert 'inkSwatchWire' in host and 'await app.sendChat("Agent："+goal)' in host
    for base in ('#FF0000','#0000FF'):
        samples = [plate(base,target,t) for t in (0.2,0.2,1,0.35,0.35)]
        assert json.dumps(samples,separators=(',',':')) in brush
    change = delta('#457AFC','#FF0000')
    assert change == (137,27,1) and paint('#457AFC',change,1)=='#FF0103'
    assert paint('#0000FF',target,1)=='#FF0000'
    assert delta('#00FF00','#FFFFFF') == (0,-100,0)
    assert delta('#FF00FF','#000000') == (0,0,-100)
    contracts = re.findall('##"({[^\\n]+?})"##',read('StudioChatTests/Freehand19.swift'))
    assert {'0 压感变色 满压色 #FF0000','0 压感变色 主色 #0000FF'} <= {
        x['text'] for x in map(json.loads,contracts) if x.get('preset') == 'ink_profile'}
    rng = random.Random(143)
    swatch = lambda: '#%06X'%rng.randrange(1<<24)
    peak = 0
    for _ in range(50000):
        source, goal, other = swatch(), swatch(), swatch()
        change = delta(source,goal)
        assert abs(change[0])<=180 and abs(change[1])<=100 and abs(change[2])<=100
        assert paint(source,change,0) == source and paint(other,change,0) == other
        full = paint(source,change,1)
        error = max(abs(a-b) for a,b in zip(bytes.fromhex(full[1:]),bytes.fromhex(goal[1:])))
        peak = max(peak,error)
        assert error <= 5
        k = rng.randrange(101)/100
        assert plate(source,change,k)[7:] == plate(other,change,k)[7:]
    print('PASS source-only: UI + Agent wiring, pressure plates and 50000 independent HSV targets; peak RGB byte error',peak)

if __name__ == '__main__':
    check()
