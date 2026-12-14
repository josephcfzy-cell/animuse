"""Independent checks for native controls. Only original artwork is retained."""
from pathlib import Path
from zipfile import ZipFile
from math import isclose
import os,json

def read(path):
    return json.loads(ZipFile(path).read("Project.mohoproj") if path.suffix==".moho" else path.read_bytes())

def layers(doc):
    for l in doc.get('layers',[]):
        yield l
        yield from layers(l)

def verify(work):
    d = read(work/"Helio.moho")
    sky, sun, ribbon, flyer, rail = d['layers']
    assert all('layer_user_comments' not in l and 'layer_user_tags' not in l for l in d['layers'])
    assert flyer['follow_layer_uuid']==rail['uuid'] and flyer['follow_curve']==0 and flyer['rotate_to_follow']
    assert flyer['transforms']['following']['val']==[0,0,1]
    curve, = rail['mesh']['curves']
    assert len(curve['points'])==2 and curve['points'][0]['weight_out']['when']==[0,1,25,48]
    assert curve['points'][1]['offset_in']['when']==[0,1,25,48]
    assert [k['segments_on'] for k in ribbon['mesh']['curves'][0]['points']]==[True,False,True,True]
    assert ribbon['mesh']['points'][1]['width']['val']==[2.25,2.25,.5,2.25]
    assert ribbon['mesh']['curves'][0]['end_percent']['val']==[.25,.25,1,1]
    palette, = d['styles']
    assert palette['name']=='夕照'
    assert palette['fill_color']['when']==[0,1,25,48]
    assert all(s['inherited_style_name']=='夕照' for s in sun['mesh']['shapes'])
    receipt = json.loads((work/'Helio.receipt.json').read_text())
    assert receipt['verifiedInDesktopMoho'] is False and receipt['counts']['pathFollowers']==1
    assert receipt['counts']['hiddenEdges']==1 and receipt['counts']['uniformPaintTracks']==2
    assert 'private draft' not in str(receipt)
    print('PASS raw Helio: native follow UUID + progress, two live cubic handles, width, hidden segment, stroke exposure, named RGBA keys and privacy receipt')
    root = os.getenv("MOHO_FIXTURES")
    if not root: return
    totals = [0]*4
    for name in ['rocket.moho','hand puppet.moho','virus.moho','skeleton.moho','Check-Line.mohoproj']:
        src = read(Path(root)/name)
        out = {l['uuid'].lower():l for l in layers(read(work/('Style-'+name+'.moho')))}
        for layer in layers(src):
            if 'mesh' not in layer: continue
            twin = out[layer['uuid'].lower()]
            if layer.get('follow_layer_uuid'):
                assert twin['follow_layer_uuid']==layer['follow_layer_uuid'].lower()
                assert twin['rotate_to_follow']==layer['rotate_to_follow']
                ch = layer['transforms']['following']; x = twin['transforms']['following']
                lookup = dict(zip(x['when'], x['val']))
                for frame,v in zip(ch['when'],ch['val']):
                    if frame >= 1:
                        assert isclose(lookup[frame],v,abs_tol=1e-8)
                totals[0]+=1
            assert len(twin['mesh']['shapes']) >= len(layer['mesh']['shapes'])
            for orig,copy in zip(layer['mesh']['shapes'],twin['mesh']['shapes']):
                fill = orig['style']['fill_color']
                if orig['has_fill'] and len(fill['val']) > 1:
                    ch = copy['style']['fill_color']
                    lookup = dict(zip(ch['when'],ch['val']))
                    for t,c in zip(fill['when'],fill['val']):
                        assert all(abs(lookup[t][k]-value)<=.5/255 + 1e-6 for k,value in c.items()),(name,t)
                        totals[1]+=1
                if not orig['has_outline']: continue
                def edges(mesh,s):
                    for c,i in zip(s['edges']['curve'],s['edges']['segment']):
                        k = mesh['curves'][c]['points'][i]
                        yield k['segments_on'],mesh['points'][k['point']]['width']['val'][0]
                old, new = list(edges(layer['mesh'],orig)), list(edges(twin['mesh'],copy))
                assert len(old)==len(new), (name,len(old),len(new))
                if name in ('rocket.moho','skeleton.moho','Check-Line.mohoproj'):
                    for (a,x),(b,y) in zip(old,new):
                        if x!=1:
                            assert isclose(x,y,abs_tol=1e-7), (name,x,y)
                            totals[2]+=1
                if name=='virus.moho':
                    missing = sum(not on for on,w in old)
                    assert sum(not on for on,w in new) == missing
                    totals[3]+=missing
    assert totals==[2,23,40,4],totals
    print('PASS raw 5 source archives: %d live path bindings, %d RGBA source keys, %d pressure samples, %d hidden edge uses independently compared' % tuple(totals))

def pixels(work, render, Image):
    def frames(name):
        path = work/(name+'.html')
        _, svg, _ = render.extract(path)
        return dict(render.frames(path,svg,480,270,1,range(48)))
    a,b = frames('HelioBefore'),frames('Helio')
    assert len(a)==len(b)==len(set(b.values()))==48
    strip = Image.new("RGB",(480,270*3))
    error = []
    for n in range(48):
        error.append(sum(x!=y for x,y in zip(a[n],b[n])))
        if n in (0,24,47):
            frame = Image.frombytes("RGBA",(480,270),b[n],"raw","BGRA").convert("RGB")
            expected = (255,96,112) if n==24 else (255,155,72)
            assert frame.getpixel((411,56)) == expected,(n,frame.getpixel((411,56)))
            strip.paste(frame,(0,270*(0 if n==0 else 1 if n==24 else 2)))
    assert max(error)<0.0005*480*270*4,error
    strip.save(work/'Helio.png')
    print("PASS Helio native→Moho→native HTML rendering: 48 distinct frames, %d byte-identical frames, worst %d differing bytes / 518400; three independent RGBA probes" % (error.count(0),max(error)))
