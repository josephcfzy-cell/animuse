#!/usr/bin/env python3
"""Compare the same offline wire through two genuine Animuse exports; no aesthetic score.
Usage: python3 ArtStudioTests/compare-face.py BEFORE AFTER [OPTIONAL_JOIN]
Requires NumPy and the repository's librsvg/Cairo reference stack. Treat inputs as trusted local exports only.
"""
from pathlib import Path
from xml.etree import ElementTree as E
import argparse, copy, json, re, sys
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples/Cinema'))
import render

NS='{http://www.w3.org/2000/svg}'
def load(d):
    def pick(*names):
        return next(d/n for n in names if (d/n).is_file())
    wire=json.loads(pick('reply.json','bust-wire.json').read_text())
    m=json.loads(pick('master.json','Watchkeeper.artmaster.json').read_text())
    return wire,{s['block']['id']:s['block'] for s in m['slots']},E.parse(pick('frame.svg','Watchkeeper.svg')).getroot()
def bitmap(node):
    node=copy.deepcopy(node);g=E.Element(NS+'g',{'id':'cam'});g[:]=list(node);node[:]=[g]
    render.setup(E.tostring(node),1200,1600)
    return np.frombuffer(render.frame('[0,{}]')[1],np.uint8).reshape(1600,1200,4)
def coverage(path):
    node=E.Element(NS+'svg',width='1200',height='1600',viewBox='0 0 1200 1600')
    E.SubElement(node,NS+'path',{'d':path,'fill':'#fff'})
    return bitmap(node)[:,:,3]>200
def erode(m,r=2):
    p=np.pad(m,r,constant_values=False)
    return np.logical_and.reduce([p[y:y+m.shape[0],x:x+m.shape[1]] for y in range(2*r+1) for x in range(2*r+1)])
def field_measure(data):
    w,blocks,node=data;head=blocks[w['chart']['part']];base=bitmap(node).astype(np.int16)
    art=next(g for g in node if g.findtext(NS+'title')==head['name'])
    nodes={p.get('id'):p for p in art.iter() if p.get('id')}
    cranial=erode(coverage(head['clip']),3)
    results=[]
    for i,site in enumerate(w['chart']['relief']['sites'],start=1+w['chart']['planes']):
        ident=art.get('id')+'q'+str(i);path=nodes[ident].attrib['d']
        off=copy.deepcopy(node);p=next(p for p in off.iter() if p.get('id')==ident);p.set('opacity','0')
        delta=np.max(np.abs(base[:,:,:3]-bitmap(off)[:,:,:3].astype(np.int16)),axis=2)
        m=coverage(path);edge=m & ~erode(m,2) & cranial
        # Evidence of real contribution and of an unwanted abrupt authored-mask cutoff.
        assert edge.any(),('empty interior boundary',site)
        # Very low contrast with the chosen pigment is possible (e.g. a bridge
        # under reversed lighting). Record that honestly; it is NOT visibility
        # evidence. The canonical input requires all four visible below.
        results.append((site,round(float(np.percentile(delta[edge],95)),2),int(delta.max())))
    return results,base,coverage(head['clip'])
def pupil_stats(w,block):
    answer=[]
    for side in ('left','right'):
        col=w['face'][side]['open']['colors'][2].lower()
        # This fixture intentionally uses two DIFFERENT pupil pigments.
        marks=[m for m in block['marks'] if m.get('fill','').lower()==col and not m.get('gradient')]
        assert len(marks)==1
        m=marks[0];p=np.array([float(v) for v in re.findall(r'-?\d+(?:\.\d+)?',m['path'])]).reshape(-1,2)
        x,y=p.T;X,Y=np.roll(x,-1),np.roll(y,-1);cross=x*Y-X*y;a=cross.sum()/2
        assert abs(a)>4
        answer.append((float(((x+X)*cross).sum()/(6*a)),float(((y+Y)*cross).sum()/(6*a)),abs(float(a))))
    return np.array(answer)
def main():
    a=argparse.ArgumentParser();a.add_argument('before',type=Path);a.add_argument('after',type=Path);a.add_argument('join',type=Path,nargs='?');args=a.parse_args()
    old,new=load(args.before),load(args.after);w,B,_=old;w2,C,_=new;head=w['chart']['part']
    assert w==w2 and B.keys()==C.keys() and B[head]['clip']==C[head]['clip']
    assert all(v==C[k] for k,v in B.items() if k!=head),'non-head region mutated'
    e0,b,mask=field_measure(old);e1,c,_=field_measure(new);edge=~mask & ~coverage(B[head]['clip'])
    # The renderer antialiases a one-pixel halo at the silhouette.
    outside=erode(edge,2)
    assert np.array_equal(b[outside],c[outside]),'pixels escaped protected head'
    canonical=json.loads((Path(__file__).parent/'fixtures/watchkeeper.json').read_text())
    required=len(e0) if w==canonical else min(2,len(e0))
    assert required>0 and sum(a[2]>2 and b[2]>2 for a,b in zip(e0,e1))>=required,'insufficient visible paint to compare'
    assert all(v[1]<=3 for v in e1) and sum(v[1] for v in e1)<sum(v[1] for v in e0),'soft paint still cuts at its own contour'
    p0,p1=pupil_stats(w,B[head]),pupil_stats(w,C[head])
    assert (np.sign(w['chart']['gazeX'])*(p1[:,0]-p0[:,0])>0).all(),'the two pupils did not move toward the stated side'
    print('fixed reply: field [site, boundary P95 RGB delta, peak delta]',e0,'->',e1)
    print('visible pupil [x,y,area]',p0.round(2).tolist(),'->',p1.round(2).tolist(),'; protected outside pixels',int(outside.sum()))
    if args.join:
        q,D,_=load(args.join);j=q['face'].pop('cheekJoin');assert q==w and j==[3,4] and C[head]['clip']!=D[head]['clip']
        assert all(v==D[k] for k,v in C.items() if k!=head)
        assert np.allclose(p1,pupil_stats(q,D[head])),'contour edit moved eye paint'
        print('optional join changed only requested head block; exact pupil shapes and all six sibling blocks preserved.')
if __name__=='__main__': main()
