"""Sample the shipped JavaScript (Node) and standalone SVG (librsvg/Cairo).
Pass the SmartShapeTests output directory, or StudioChatTests' R13 folder.
No model/golden images, native render textures or controller code are used.
"""
import math
import sys

import numpy as np
from PIL import Image
from pixels import root, html, still

def run():
    size = (320,192)
    chat = (root / 'After.html').is_file()
    names = ['After'] if chat else ['paint-dial','paint-mask','paint-fill']
    max_error = 0
    for name in names:
        frames = html(name,size,range(49))
        assert len(frames) == 49
        for i,rgb in frames.items():
            u = i/48
            alpha, pen_alpha = 1-u/4, 1-u/2
            fill = np.array((64+128*u,96-32*u,128-64*u))
            stroke = np.array((32+160*u,96+32*u,176-112*u))
            edge = 34 if chat else 24
            y = 80
            matte = name in ['paint-mask','paint-fill']
            no_pen = name == 'paint-fill'
            def expect(px,actual):
                nonlocal max_error
                delta = np.max(np.abs(px.astype(float)-actual))
                assert delta <= 3.0, (name,i,px,actual,delta)
                max_error = max(max_error,delta)
            expect(rgb[y,60],alpha*(255 if matte else fill))
            expect(rgb[y,edge-1],0 if no_pen else pen_alpha*(255 if matte else stroke))
            first = np.nonzero(rgb[y,:,0] > 7)[0][0]
            assert abs(first - (edge if no_pen else edge-2-8*u)) <= 1.0,(name,i,first)
            if not chat:
                expect(rgb[152,144],0 if no_pen else pen_alpha*(255 if matte else stroke))
            if name == 'paint-dial':
                # Analytic linear-ramp sampling: inverse translation, rotation
                # and scale at a pixel centre, then interpolate the keyed stops.
                sample = np.array([(155.5-130)/84,(80.5-28)/88])
                center = np.array([0.5+0.12*u,0.5-0.08*u])
                axis = np.array([math.cos(u*math.pi/2),math.sin(u*math.pi/2)])
                t = np.clip(0.5+(sample-center).dot(axis)/(1+0.2*u),0,1)
                a = np.array([32,64,96])+np.array([32,16,32])*u
                b = np.array([128,128,160])+np.array([16,16,-16])*u
                tint = np.array([128,-32,-64])*u
                expected = np.clip(a+tint,0,255)*(1-t)+np.clip(b+tint,0,255)*t
                expect(rgb[80,155],alpha*expected)
            if i % 12 == 0:
                compare = still(name,i,size)
                err = np.abs(compare.astype(float)-rgb.astype(float))
                assert err.mean() < 0.1,(name,i,err.mean(),err.max())
        if not matte:
            assert len({frames[i].tobytes() for i in range(49)}) == 49
            Image.fromarray(np.hstack([frames[i] for i in [0,24,48]])).save(root/(name+'.png'))
        print(f'PASS {name}: 49 JS frames + 5 SVG; worst independent RGB error {max_error:.3f}/255')
    if not chat:
        frames = html('Koi-Light',(800,450),[0,12,24,36,48,60])
        assert len(frames) == 6
        for i,rgb in frames.items():
            err = np.abs(still('Koi-Light',i,(800,450)).astype(float)-rgb.astype(float))
            # Stationary landscape is flattened by HTML while SVG keeps
            # curves (the unmodified Moon-Koi fixture gives 0.18–0.21).
            # Bound full-frame differences AND the opaque, moving fish.
            assert err.mean() < 0.25,(i,err.mean())
            assert err[200:260,390:550].mean() < 0.03,(i,'fish',err.mean())
        water = frames[0][200:260,390:550].astype(float)
        gold = frames[36][200:260,390:550].astype(float)
        assert gold[:,:,0].mean() - water[:,:,0].mean() > 35
        assert water[:,:,2].mean() - gold[:,:,2].mean() > 25
        Image.fromarray(np.vstack([np.hstack([frames[i] for i in row]) for row in [[0,12,24],[36,48,60]]])).save(root/'Koi-Light.png')
        print('PASS Koi-Light: 6 matched HTML/SVG views, signed paint rig plus two original deformation dials')

if __name__ == '__main__':
    run()
