#!/usr/bin/env python3
"""Independent reads of reopened, production HTML-player frames and static SVG."""
import json
from pathlib import Path
import sys
from zipfile import ZipFile
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples/Cinema'))
import render

folder = Path(sys.argv[1])
agent = '--ai' in sys.argv[2:]
W, H = 256, 192
frames = list(range(25))
stills = list(range(0,25,3))
paths = [(20,212,24),(48,192,64),(66,162,104)]
modes = ['serial','reverse','parallel','parallelReverse','alternate']
peak = 0.0

def array(raw):
    return np.frombuffer(raw,np.uint8).reshape(H,W,4)

def single(name,f):
    svg = (folder/f'{name}-{f}.svg').read_text()
    if 'id="cam"' not in svg:
        i = svg.index('>',svg.index('<svg')) + 1
        svg = (svg[:i] + '<g id="cam">' + svg[i:]).replace('</svg>','</g></svg>')
    render.setup(svg,W,H)
    return array(render.frame(json.dumps([f,{}]))[1])

def outputs(name):
    global peak
    with ZipFile(folder/(name+'.animuse-pack')) as z:
        assert z.testzip() is None
        data = json.loads(z.read('project.json'))
        assert 'layers' in data
    page = folder/(name+'.html')
    _, svg, meta = render.extract(page)
    assert (meta['w'],meta['h'],meta['n'],meta['fps']) == (W,H,31,24), (name,meta['n'])
    player = {f:array(raw) for f,raw in render.frames(page,svg,W,H,1,frames)}
    assert set(player)==set(frames)
    for f in stills:
        native, live = single(name,f), player[f]
        error = np.abs(native.astype(np.int16)-live).sum() / max(1,np.count_nonzero(live[:,:,3]))
        peak = max(peak,error)
        assert error < 1.5, (name,f,error)
    return player

def check_direction(live,mode,stagger):
    total = sum(b-a for a,b,_ in paths)
    for f,image in live.items():
        cursor = 0
        for i,(a,b,y) in enumerate(paths):
            x = np.nonzero(image[y,:,3] > 127)[0]
            if mode in ('serial','reverse'):
                from_here = cursor if mode=='serial' else total - (cursor+b-a)
                length = np.clip((f/24)*total - from_here,0,b-a)
            else:
                lag = stagger * i / 2
                length = (b-a)*np.clip((f/24-lag)/(1-stagger),0,1)
            if length < 1e-6:
                assert not len(x), (mode,f,i,'should be empty',x)
            else:
                reverse = mode in ('reverse','parallelReverse') or (mode=='alternate' and i==1)
                lo,hi=(b-length,b) if reverse else (a,a+length)
                assert len(x)>0 and abs(x.min()-lo+4)<1.05 and abs(x.max()+1-hi-4)<1.05,(mode,f,i,x,lo,hi)
                assert np.all(np.diff(x)==1), (mode,f,i,'broken stroke')
            cursor += b-a

def check_brush(live):
    rows = [v[129:176,32:224] for v in live.values()]
    assert len({x.tobytes() for x in rows}) == len(frames)
    # Reconstruct the visible centre and thickness from alpha coverage, not
    # from Swift samples. Freeze keeps spatial phase while strength changes.
    centres, widths, colour = [], [], []
    for row in rows:
        a = row[:,:,3].astype(float)/255
        area = a.sum(axis=0)
        centres.append((a*np.arange(129.5,176.5)[:,None]).sum(axis=0)/area)
        widths.append(area)
        solid = row[13:34,:,3] > 248
        rgb = row[13:34,:,:3][solid].astype(float)
        colour.append(np.std(rgb,axis=0).mean())
    assert np.max(abs(centres[0]-152)) < .1 and np.max(abs(widths[0]-16)) < .1
    assert colour[0] < .01 and colour[-1] > 12
    assert np.std(centres[-1]) > 1.6 and np.std(widths[-1]) > 1.4
    assert np.corrcoef(colour,frames)[0,1] > .99
    assert np.corrcoef(centres[12],centres[24])[0,1] > .75
    assert np.corrcoef(widths[12],widths[24])[0,1] > .65
    print('PASS D11 OUTPUT: 25 distinct brush frames; measured centre/width std %.2f/%.2f px, colour std %.2f levels, seed held.' %
          (np.std(centres[-1]),np.std(widths[-1]),colour[-1]))

def check_motion(live):
    # Undo only the known integer world translation. The local redrawn
    # texture must still vary at each moving position and hold on the rests.
    seen = {}
    for f,img in live.items():
        dx = min(12,max(0,2*(f-6)),2*(24-f))
        evidence = img[126:180, 24+dx:232+dx].tobytes()
        assert seen.setdefault(dx,evidence)==evidence, (f,dx,'texture flicker on rest/return')
    assert len(seen)==len(set(seen.values()))==7, 'translation alone did not change local texture'

native = outputs('Native')
check_direction(native,'alternate',.5)
check_brush(native)
if agent:
    for source in ['Chat','Panel']:
        receipt = json.loads((folder/(source+'.receipt.json')).read_text())
        assert receipt['tools'] == ['ink_key','ink_key','ink_brush','ink_brush']
        assert receipt['state'] == 'committed_in_document' and receipt['providerVerified'] is False
        again = outputs(source)
        for f in frames:
            assert np.array_equal(native[f],again[f]), (source,f,'differs from manual edit')
        clock = json.loads((folder/(source+'Motion.receipt.json')).read_text())
        assert clock['tools'] == ['ink_brush'] and not clock['providerVerified']
        check_motion(outputs(source+'Motion'))
    print('PASS D11 AI OUTPUT: both controllers hold during rests, redraw with motion and repeat identical return poses.')
    print('PASS D18 OUTPUT: both committed AI paths = editable native reference; 125 HTML frames + 45 SVGs incl. clock cases; worst normalised deviation %.4f.'%peak)
else:
    for mode in modes:
        check_direction(outputs(mode),mode,0)
    for r in [1,2,4]:
        sheet = outputs('Frame'+str(r))
        assert len({x.tobytes() for x in sheet.values()}) == 1+24//r
        for f in frames:
            assert np.array_equal(sheet[f],sheet[f-f%r])
    check_motion(outputs('Motion'))
    print('PASS D11 CLOCK OUTPUT: 100 HTML frames + 36 SVGs; projected motion vs stationary holds and 1/2/4 frame redraw.')
    nib = outputs('Nib')
    for f in frames:
        # Sliding window on three different length paths at once. 2->16 px.
        diameter = 2+14*f/24
        for a,b,y in paths:
            x = np.nonzero(nib[f][y,:,3] > 127)[0]
            hi = b - (b-a)*0.75*f/24
            lo = hi - (b-a)*0.25
            assert abs(x.min()-lo+diameter/2)<1.5 and abs(x.max()+1-hi-diameter/2)<1.5
            assert abs(nib[f][y-10:y+10,round((hi+lo)/2),3].sum()/255-diameter)<0.1
    mask = outputs('Mask')
    for f in frames:
        assert np.array_equal(mask[f][:,:,3],native[f][:,:,3]), (f,'mask')
    liquid = outputs('Liquid')
    for f in frames:
        assert all(np.array_equal(liquid[f][y,x],[51,187,255,255]) for x,y in [(64,60),(184,60)]),f
    # Both rectangles start at their top-left corner. 25% paints 60px:
    # first path across the top, second down the left and onto the bottom.
    actual = [liquid[6][y,x,0] > 90 for x,y in [(60,40),(20,60),(184,40),(144,60),(154,80),(184,80)]]
    assert actual == [True,False,False,True,True,False], actual
    print('PASS D18 OUTPUT: five modes, staggered alternating reveal, sliding variable nib, mask and CSG; 325 HTML frames + 117 SVGs incl. clock cases; worst normalised deviation %.4f.'%peak)
