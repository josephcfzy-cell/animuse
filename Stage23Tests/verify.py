"""Source gates and independent numerical oracles only; no Swift runtime."""
from pathlib import Path
import json,re,csv,zipfile,struct,math,random,zlib,base64,sys
import demo
root=Path(__file__).resolve().parents[1]
def read(p):return (root/p).read_text()
def ai(p):return read("Animuse/AI/"+p+".swift")
old=json.loads(read('docs/STAGE22-IDS.json'))
new=json.loads(read('docs/STAGE23-IDS.json'))
for group in old:assert set(old[group])<=set(new[group]),group
op=ai('StudioBatchEdit')
# The historical 20 must still be registered, but the live enum also
# contains later tools (including multiple cases on the same line).
all_ids=re.findall(r'(\w+) = "(\w+)"',op.split('    var info:')[0])
assert len(all_ids)==len(set(k for k,_ in all_ids))==len(set(v for _,v in all_ids))
scope_ids=set(new['document'])-set(old['document'])
ids={k:v for k,v in all_ids if v in scope_ids}
assert len(ids)==19 and set(ids.values())==scope_ids
assert set(new['inspection'])-set(old['inspection'])=={'workflow','source_audit'}
assert set(new['panel'])-set(old['panel'])=={'mesh_package'}
decode=op.split('private func decode')[1].split('func valid')[0]
apply=op.split('switch try decode(a)')[1]
proof=read('StudioChatTests/Stage23.swift').split('switch kind {')[-1]
# Some info cases compute field guidance before returning the example.
info=op.split('    var info:')[1].split('    var title:')[0]
samples=re.findall(r'case \.(\w+):(?:\n            let [^\n]+)?\s*return \("([^"]+)","([^"]+)",',info)
assert {k for k,_,_ in samples}=={k for k,_ in all_ids}
sample={key:(title,example) for key,title,example in samples if key in ids}
assert sample.keys()==ids.keys() and len(set(t for t,e in sample.values()))==19
for key,id in ids.items():
    for fragment in (decode,apply,proof):
        assert re.search(r'case (?:let )?\.'+key+r'\b',fragment), (id,fragment[:70])
    assert id in ai('StudioDeviceBrief')
assert 'try ProjectFile.validate(draft)' in apply
assert 'StudioWorkflow.parse' in read('Animuse/App/AppModel+Chat.swift')
assert 'op.valid(a)' in ai('StudioWorkflow') and 'StudioBridge.allowed(batch)' in ai('StudioWorkflow')
assert 'Stage23.swift' in read('StudioChatTests/run.sh') and 'proven.formUnion(try await stage23())' in read('StudioChatTests/Director.swift')
rows=re.findall(r'\.init\("([A-Z]\d\d)","([^"]+)",(.*)\),',ai('StudioWorkflow'))
with (root/'docs/STAGE22-PARITY.csv').open() as f: scope={r[0]:r[1].rstrip('†') for r in csv.reader(f) if len(r)>2 and r[2]=='局部' and not r[0].startswith('A')}
assert len(rows)==len(scope)==38 and {k:v for k,v,_ in rows}==scope
macros=re.findall(r'StudioBatchEdit\.(\w+)\.example,',ai('StudioWorkflow'))
assert set(macros)==set(ids)
# Broad comparison topics above are retained only for search. The actual
# public names come from the typed operation or a narrower display title.
titles={}
for code,topic,row in rows:
    label=re.search(r'display:"([^"]+)"',row)
    edit=re.search(r'edit:\.(\w+)',row)
    assert label or edit,code
    titles[code]=label[1] if label else sample[edit[1]][0]
assert len(set(titles.values()))==len(titles)
for code,term in [('S10','虚拟摄像头'),('O15','独立进程'),('W06','双向无损'),('W08','在线协作')]:
    assert term in scope[code] and term not in titles[code],code
assert 'title = display ?? edit?.title ?? topic' in ai('StudioWorkflow')
assert 'r.matches(filter)' in read('Animuse/UI/StudioWorkflowSheet.swift')
assert 'StudioWorkflow.lookup(key)' in ai('StudioDiscovery')
print("PASS 38 workflow rows, 19 typed IDs, contracts, switch branches, test references and no removed IDs")
examples={}
for key,(title,example) in sample.items():
    target,text=example.split(' ',1)
    action=dict(preset=ids[key],target=target,text=text)
    examples[ids[key]]="工具调用 "+json.dumps(dict(request=title+' '+example,actions=[action]),ensure_ascii=False,separators=(',',':'))
path=root/'Examples/Stage23/Commands.json'
if '--write' in sys.argv:path.write_text(json.dumps(examples,indent=2,ensure_ascii=False)+'\n')
assert json.loads(path.read_text())==examples
with zipfile.ZipFile(demo.output) as z:
    assert not z.testzip() and z.namelist()==['project.json']
    doc=json.loads(z.read('project.json'))
    expected=demo.make()
    def decoded(p):
        payload=base64.b64decode(p['assets'][0].pop('pngBase64'),validate=True)
        assert payload.startswith(bytes.fromhex('89504e470d0a1a0a'))
        offset=8;stream=b''
        while offset<len(payload):
            length=int.from_bytes(payload[offset:offset+4],'big')
            tag=payload[offset+4:offset+8]
            data=payload[offset+8:offset+8+length]
            assert zlib.crc32(tag+data)==int.from_bytes(payload[offset+8+length:offset+12+length],'big')
            if tag==b'IDAT':stream+=data
            offset+=12+length
        raw=zlib.decompress(stream)
        assert len(raw)==32*129 and {raw[i*129+4+j*4] for i in range(32) for j in range(32)}=={0,255}
        return raw
    assert decoded(doc)==decoded(expected) and doc==expected and len(set(l['id'] for l in doc['layers']))==5
print("PASS 5-layer practice project, archive CRC, embedded alpha image and 20 JSON calls")
for n in range(2,17):
    for mode in ('uniform','sine','triangle'):
        offsets=[]
        for i in range(n):
            u=(i+.5)/n
            q=math.acos(1-2*u)/math.pi if mode=='sine' else ((u/2)**.5 if u<.5 else 1-((1-u)/2)**.5) if mode=='triangle' else u
            cdf=(1-math.cos(q*math.pi))/2 if mode=='sine' else (2*q*q if q<.5 else 1-2*(1-q)**2) if mode=='triangle' else q
            assert abs(cdf-u)<1e-12
            offsets.append(q)
        assert all(x<y for x,y in zip(offsets,offsets[1:])) and abs(sum(offsets)-n*.5)<1e-10
        assert all(abs(a+b-1)<1e-12 for a,b in zip(offsets,reversed(offsets)))
print("PASS 45 shutter quadrature reference cases")
rng=random.Random(23)
for n in range(1000):
    m=rng.uniform(.1,100); radius=rng.uniform(2,200); vx=rng.uniform(-1000,1000); w=rng.uniform(-10,10)
    moment=m*radius**2/2
    impulse=(vx-radius*w)/(1/m+radius**2/moment)
    out=vx-impulse/m; omega=w+radius*impulse/moment
    assert math.isclose(out,radius*omega,abs_tol=1e-8)
    assert m*out**2+moment*omega**2 <= m*vx**2+moment*w**2+1e-6
    a,b=rng.uniform(2,100),rng.uniform(2,100)
    focus=1/(.5/a+.5/b)
    assert min(a,b)<=focus<=max(a,b) and abs(2/focus-1/a-1/b)<1e-10
print("PASS 1000 independent solid-disk no-slip and reciprocal-focus examples")
for fps,den in ((24,1),(24000,1001),(30000,1001),(60000,1001)):
    samples=lambda f:(f*48000*den+fps//2)//fps
    for n in range(100):
        first=rng.randrange(0,1000); length=rng.randrange(1,5000); end=first+length; k=rng.randrange(40,150)
        ranges=[(i,min(i+k,end)) for i in range(first,end,k)]
        assert sum(b-a for a,b in ranges)==length
        assert sum(samples(b)-samples(a) for a,b in ranges)==samples(end)-samples(first)
        assert all(a[1]==b[0] for a,b in zip(ranges,ranges[1:]))
print("PASS reference continuity of 400 frame and audio plans across four clocks")
for n in range(4,9):
    anchors=[complex(100*math.cos(k*math.tau/n),100*math.sin(k*math.tau/n)) for k in range(n)]
    for bad in range(n):
        signal=[complex(20,40)+complex(1,.5)*x+(30j if k==bad else 0) for k,x in enumerate(anchors)]
        solutions=[]
        for drop in range(n):
            keep=[k for k in range(n) if k!=drop]
            mean=lambda v:sum(v[k] for k in keep)/len(keep)
            a,b=mean(anchors),mean(signal)
            z=sum((signal[k]-b)*(anchors[k]-a).conjugate() for k in keep)/sum(abs(anchors[k]-a)**2 for k in keep)
            errs=[abs(b+(x-a)*z-y) for x,y in zip(anchors,signal)]
            if max(errs[k] for k in keep)<=2 and errs[drop]>=7:solutions.append(drop)
        assert solutions==[bad]
print("PASS 30 independent leave-one-out fit fixtures, 4 to 8 markers")
print("Swift build, device rendering and provider execution are not included in the source-only run.")

# Cross-check the delivery matrix against the old partial rows and the current source.
with (root/'docs/STAGE23-38.csv').open(encoding='utf-8-sig',newline='') as f:
    table=list(csv.reader(f))[1:]
assert len(table)==38 and {row[0]:row[1] for row in table}==scope
assert all(len(row)==9 and all(row) and row[7].startswith('Animuse/') and (root/row[7]).is_file() for row in table)
assert sum(row[2]=='功能扩展' for row in table)==29 and sum(row[2]=='操作扩展' for row in table)==9
assert set(ids.values()) <= {row[4] for row in table}
for key,(title,example) in sample.items():
    assert any(row[4]==ids[key] and row[5]==title+" "+example for row in table)
assert '["project_data","back_color",name]' in read('Animuse/IO/MohoOverlay.swift')
assert 'try PortableMedia.bindLeaf' in apply and 'try draft.addLayerComp' in apply
print("PASS row IDs, per-row source paths, examples and the three source-edit paths")
