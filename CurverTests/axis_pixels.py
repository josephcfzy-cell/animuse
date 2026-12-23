"""Independent source-axis chart verification. Exported Node player and
librsvg-backed SVG, never the Swift evaluator. No iOS/Metal runtime assumed."""
from pathlib import Path
import sys
import zipfile
import json
from PIL import Image
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1])
W,H=320,256

def pixels(r):
    return np.array(Image.frombytes('RGBA',(W,H),r,'raw','BGRA').convert('RGB'))

def image(name,i):
    s=(root/f'{name}-{i}.svg').read_text().replace('<defs>','<g id="cam"></g><defs>')
    render.setup(s,W,H)
    return pixels(render.frame('[0,{}]')[1])

def mask(frame):
    return (frame[:,:,0]>120) | (frame[:,:,1]>125)

def test(name,axis):
    with zipfile.ZipFile(root/(name+'.animuse-pack')) as z:
        assert z.testzip() is None
        p=json.loads(z.read(next(f for f in z.namelist() if f.endswith(('.json','.animuse')) and 'manifest' not in f)))
        c=p['layers'][0]['curvers'][0]
        assert not p['bones'] and c==p['layers'][1]['curvers'][0]
        assert c['sharedID'] and len(c['keys'])==1
        assert [k['time'] for k in c['axisKeys']]==[0,1]
        assert (c['axisKeys'][1]['points']!=c['restPath'])==axis
    html=root/(name+'.html')
    _,svg,_=render.extract(html)
    rendered={i:pixels(raw) for i,raw in render.frames(html,svg,W,H,1,range(25))}
    assert len(rendered)==25
    strip=Image.new('RGB',(W*5,H))
    centers=[]
    for i in range(25):
        data=rendered[i]
        bitmap=mask(data)
        record=[]
        for layer in range(2):
            region=bitmap[layer*128:(layer+1)*128]
            ys=np.flatnonzero(region[:,160])
            assert 14<=ys.size<=18,(name,i,layer,'width',len(ys))
            center=(int(ys.min())+int(ys.max())+1)/2
            target=70-26*i/24 if axis else 70
            assert abs(center-target)<1.3,(name,i,center,target)
            side=np.flatnonzero(region[:,96])
            record.append((int(side.min())+int(side.max())+1)/2)
        assert abs(record[0]-record[1])<=1.5
        centers.append(record[0])
        if i%6==0:
            svg=image(name,i)
            changed=np.count_nonzero(bitmap!=mask(svg))
            assert changed<=150,(name,i,'SVG mismatch',changed)
            strip.paste(Image.fromarray(data),(W*(i//6),0))
    assert abs(centers[-1]-centers[0])>=1.5,(name,centers)
    assert np.count_nonzero(mask(rendered[0])!=mask(rendered[24]))>400
    strip.save(root/(name+'-Pixels.png'))
    print('PASS R11 AXIS PIXELS',name,'25 HTML + 5 SVG frames; unchanged pose, off-center Y samples',centers[::6])

def committed(name):
    height=384
    with zipfile.ZipFile(root/(name+'.animuse-pack')) as z:
        assert z.testzip() is None
        p=json.loads(z.read(next(f for f in z.namelist() if f.endswith(('.json','.animuse')) and 'manifest' not in f)))
        c=p['layers'][0]['curvers'][0]
        assert len(p['layers'])==3 and c['sharedID'] and all(l['curvers'][0]==c for l in p['layers'])
        assert [k['time'] for k in c['axisKeys']]==[0,.5] and len(c['keys'])==1
        left,right=c['axisKeys']
        assert left['tensions']==[1,1,1] and left['points']==c['restPath']
        assert right['tensions']==[1,1.3,1] and right['points']==[c['start'],dict(x=160,y=82),c['end']]
        assert not any(k['hold'] or k['easing']!='linear' for k in (left,right))
    if name.endswith('Axis') and name in ('ChatAxis','PanelAxis'):
        receipt=json.loads((root/(name+'-Receipt.json')).read_text())
        assert receipt['tools']==['curver_axis'] and receipt['state']=='committed_in_document'
        assert receipt['protocol']=='animuse.receipt.v1' and receipt['revision']==5
        assert receipt['providerVerified'] is False and receipt['fileWritten'] is False
        assert [receipt[k+'Delta'] for k in ('asset','layer','bone')]==[0,0,0]
        with zipfile.ZipFile(root/(name[:-4]+'.animuse-pack')) as z:
            original=json.loads(z.read(next(f for f in z.namelist() if f.endswith(('.json','.animuse')) and 'manifest' not in f)))
        for layer in p['layers']:
            del layer['curvers'][0]['axisKeys']
        assert p==original,(name,'unexpected changes to source art, pose, IDs or controls')
    def rgb(r):
        return np.array(Image.frombytes('RGBA',(W,height),r,'raw','BGRA').convert('RGB'))
    path=root/(name+'.html')
    _,svg,_=render.extract(path)
    frames={i:rgb(raw) for i,raw in render.frames(path,svg,W,height,1,range(25))}
    assert len(frames)==25
    proof=Image.new('RGB',(W*5,height))
    samples=[]
    def measure(im,i,j,center,gain):
        band=im[j*128:(j+1)*128]
        bitmap=mask(band)
        y=np.flatnonzero(bitmap[:,160])
        assert y.size and y.size==y[-1]-y[0]+1,(name,i,j,'fragmented')
        actual=(int(y.min())+int(y.max())+1)*0.5
        assert abs(actual-center)<=1.2,(name,i,j,center,actual)
        assert abs(y.size-16*gain)<=2,(name,i,j,16*gain,y.size)
        color=[[244,199,89],[70,236,193],[239,119,172]][j]
        assert np.max(np.abs(np.asarray(color)-band[int(actual),160]))<=4
        return actual,int(y.size)
    for i in range(25):
        phase=(i-12)/12
        gain=1+(0.25 if phase<0 else 0.5)*phase
        center=70+(24 if phase<0 else 36)*phase-min(12,i)*gain
        m=mask(frames[i])
        samples.append([measure(frames[i],i,j,center,gain) for j in range(3)])
        if not i%6:
            markup=(root/f'{name}-{i}.svg').read_text().replace('<defs>','<g id="cam"></g><defs>')
            render.setup(markup,W,height)
            decoded=rgb(render.frame('[0,{}]')[1])
            for j in range(3):
                measure(decoded,i,j,center,gain)
            delta=np.count_nonzero(mask(decoded)!=m)
            assert delta<=150,(name,i,delta)
            proof.paste(Image.fromarray(frames[i]),(W*(i//6),0))
    proof.save(root/(name+'-Pixels.png'))
    print('PASS R11 AXIS', 'NATIVE' if name=='Animated-DialAxis' else 'COMMITTED',name,
          '25 HTML + 5 SVGs; measured (center,width) at 0/6/12/18/24 for gold, mint, rose:',samples[::6])
    return frames

def main():
    if (root/'Chat.html').is_file() or (root/'Panel.html').is_file():
        chat,panel=[committed(n) for n in ('ChatAxis','PanelAxis')]
        assert all(np.array_equal(chat[i],panel[i]) for i in range(25))
        if len(sys.argv)>2:
            native=Path(sys.argv[2])
            for name in ('ChatAxis','PanelAxis'):
                title='<title>R11 · 同风异彩</title>'.encode('utf8')
                player=(root/f'{name}.html').read_bytes()
                assert player.count(title)==1 and player.replace(title,b'<title>Sail</title>')==(native/'Animated-DialAxis.html').read_bytes()
                for f in [0,6,12,18,24]:
                    assert (root/f'{name}-{f}.svg').read_bytes()==(native/f'Animated-DialAxis-{f}.svg').read_bytes(),(name,'literal SVG',f)
                assert (root/f'{name}-Pixels.png').read_bytes()==(native/'Animated-DialAxis-Pixels.png').read_bytes()
            print('PASS R11 SOURCE ORACLE: identical chat/panel players and standalone SVGs to native apart from title, unchanged originals, private local receipts')
    else:
        for kind in ['Axis','Tangent']:
            test('Animated-'+kind,kind=='Axis')
        committed('Animated-DialAxis')


if __name__=='__main__':
    main()
