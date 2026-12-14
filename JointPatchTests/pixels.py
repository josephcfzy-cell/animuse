"""Decode the real HTML exporter and compare the seam and immutable witnesses."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1])
w,h=220,140
def source(name):
    html=root/f'Joint-Patch-{name}.html'
    _,svg,_=render.extract(html)
    decoded=dict(render.frames(html,svg,w,h,1,[0,24]))
    def pix(f,x,y):
        i=4*(y*w+x)
        b,g,r,a=decoded[f][i:i+4]
        return (r,g,b,a)
    return decoded,pix
before,p=source('Before')
after,q=source('After')
orange=(247,140,71,255)
outline=(74,42,64,255)
for t in (0,24):
    for x,y in ((91,70),(92,70)):
        assert p(t,x,y)==outline and q(t,x,y)==orange, (t,x,y,p(t,x,y),q(t,x,y))
    assert p(t,192,95)==q(t,192,95)==(87,156,190,255)
    assert p(t,118,54)==q(t,118,54)  # outside the stencil
    assert p(t,102,107)==q(t,102,107)==(0,0,0,0)
assert before[0]!=after[0] and before[24]!=after[24] and after[0]!=after[24]
print("PASS decoded pixels: two real poses cover the interior seam and preserve outer silhouette and unrelated witness.")

# Run the actual JS clock; compare it to the separate still SVG writer.
# A source-only render proves the fill is sampled in the *source* bounds.
def playback(label):
    html=root/(label+'.html')
    _,svg,data=render.extract(html)
    seq=list(range(25))+[3,18,0]
    frames=list(render.frames(html,svg,w,h,1,seq))
    assert len(frames)==len(seq) and [item[0] for item in frames]==seq
    assert all(raw==frames[f][1] for f,raw in frames[-3:]),(label,'random seek')
    if label.endswith('-After'):
        tracks=[l for l in data['layers'] if 'cap' in l]
        assert len(tracks)==1 and len(set(tracks[0]['cap']))>=20
        assert len(tracks[0]['gr'])>=25 and len(tracks[0]['paintSpace'])==6*data['n']
    return dict(frames)

def still(label,f):
    svg=(root/f'{label}-{f}.svg').read_text().replace('</svg>','<g id="cam"/></svg>')
    render.setup(svg,w,h)
    return render.frame('[0,{}]')[1]

def pixel(img,x,y):
    i=4*(w*y+x)
    b,g,r,a=img[i:i+4]
    return r,g,b,a

def diff(a,b): return max(abs(v-u) for v,u in zip(a,b))

spatial, frames, stills = 0,0,0
for gradient in ['Linear','Radial']:
    inputs={name:playback(gradient+'-'+name) for name in ['Source','Before','After']}
    assert len(set(inputs['After'].values()))==25
    for f in range(25):
        ref,base,output=(inputs[k][f] for k in ('Source','Before','After'))
        assert diff(pixel(output,92,70),pixel(ref,92,70))<=1 and diff(pixel(output,92,70),pixel(base,92,70))>20, (gradient,f,'joint',pixel(output,92,70),pixel(ref,92,70),pixel(base,92,70))
        # Compare the unobstructed gradient strip. Above it the moving
        # green inlay has its OWN stroke, which must not be copied.
        if f == 0:
            assert pixel(ref,92,64)==(68,34,51,255)
            assert pixel(output,92,64)==(23,170,113,255)
        for x in range(88,104):
            for y in range(71,81):
                assert diff(pixel(output,x,y),pixel(ref,x,y))<=1,(gradient,f,x,y,pixel(output,x,y),pixel(ref,x,y))
                spatial+=1
        for x,y in [(98,66),(192,95),(129,80),(72,70),(102,107),(92,91)]:
            assert pixel(output,x,y)==pixel(base,x,y), (gradient,f,x,y,'outside cap or foreground')
        assert pixel(output,98,66)==(168,255,20,255), (gradient,f,'unrelated badge')
        if f in (0,12,24):
            for k in ('After','Before','Source'):
                image=still(gradient+'-'+k,f)
                for x,y in [(92,70),(97,71),(95,74),(98,66),(192,95),(72,70),(102,107)]:
                    assert diff(pixel(image,x,y),pixel(inputs[k][f],x,y))<=1,(gradient,k,f,x,y,pixel(image,x,y),pixel(inputs[k][f],x,y))
                stills+=1
        frames+=1
print(f'PASS {frames} animated joint frames, {spatial} source-space gradient pixel comparisons, {stills} independent still SVG renders and nonsequential seeks; foreground badge preserved.')
