"""Verify L17 accepted AI project pixels and its retained native editability.
Run against the exact L17-Routes output of StudioChatTests. No network."""
from pathlib import Path
import sys, json, hashlib, base64
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1])
def read(name):
    data=(root/name).read_text()
    assert 'private_name' not in data and 'file://' not in data
    return json.loads(data)
before=read('AI-Bound.animuse')
after=read('AI-Updated.animuse')
def identity(project):
    assert len(project['layers'])==2
    keys=[]
    assets={a['id']:base64.b64decode(a['pngBase64']) for a in project['assets']}
    for l in project['layers']:
        assert l['portableLeaf']==hashlib.sha256(b'Animuse/leaf/v1:private_name.png').hexdigest()
        data=assets[l['assetID']]
        assert l['externalMedia']==dict(sha256=hashlib.sha256(data).hexdigest(),bytes=len(data))
        keys.append((l['id'],l['bounds'],l['anim'],l['portableLeaf']))
    return keys
assert identity(before)==identity(after)
assert before['layers'][0]['externalMedia']!=after['layers'][0]['externalMedia']
def pixels(name):
    svg=(root/name).read_text()
    assert 'private_name' not in svg and 'file://' not in svg
    render.setup(svg.replace('</svg>','<g id="cam"/></svg>'),160,90)
    return render.frame('[0,{}]')[1]
a=pixels('AI-Before.svg'); b=pixels('AI-Updated.svg')
def rgba(img,x,y):
    off=4*(160*y+x)
    blue,g,r,alpha=img[off:off+4]
    return (r,g,blue,alpha)
witness=0
for center in [30,120]:
    for y in range(44,58):
        for x in range(center-9,center+9):
            prev,nxt=rgba(a,x,y),rgba(b,x,y)
            assert prev[2]>prev[0]+45 and nxt[0]>nxt[2]+45 and min(prev[3],nxt[3])==255,(x,y,prev,nxt)
            witness+=1
assert rgba(a,75,45)==rgba(b,75,45)
print(f'PASS L17 AI pixels: {witness} blue-to-gold witnesses across both uses, background stable, masks of access absent; IDs and native keyed transforms identical after reopening.')

# Two blue placeholders with the same basename. The user explicitly bound
# the left layer to Y and the right to X, then picked revisions in reverse.
dual=read('AI-Dual-Bound.animuse')
fresh=read('AI-Dual-Updated.animuse')
assert len(dual['layers'])==len(fresh['layers'])==2
assets={a['id']:base64.b64decode(a['pngBase64']) for a in fresh['assets']}
for old,new,shot in zip(dual['layers'],fresh['layers'],'YX'):
    route=f'Animuse/relative/v1:Private-{shot}/Scene/private_name.png'
    assert old['portableLeaf']==new['portableLeaf']==hashlib.sha256(route.encode()).hexdigest()
    assert all(old[k]==new[k] for k in ('id','bounds','anim'))
    image=assets[new['assetID']]
    assert new['externalMedia']==dict(sha256=hashlib.sha256(image).hexdigest(),bytes=len(image))
assert dual['layers'][0]['externalMedia']==dual['layers'][1]['externalMedia']
assert fresh['layers'][0]['externalMedia']!=fresh['layers'][1]['externalMedia']
dual_pixels=pixels('AI-Dual-Updated.svg')
witness=0
for y in range(44,58):
    for dx in range(-9,9):
        left=rgba(dual_pixels,30+dx,y)
        right=rgba(dual_pixels,120+dx,y)
        assert left[0]>left[2]+45 and right[1]>max(right[0],right[2])+45
        assert left[3]==right[3]==255
        witness+=2
assert rgba(dual_pixels,75,45)==rgba(a,75,45)
print(f'PASS L17 AI same-name: {witness} pixels: left gold from Y, right green from X; both aliases and animation keys retained on reopen.')
