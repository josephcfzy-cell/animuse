"""Source consistency + independent numerical checks. Does not run the Swift app."""
from pathlib import Path
import re, math, json, sys, zlib, struct, subprocess, tempfile
root=Path(__file__).resolve().parents[1]
def source(path):
    return (root/'Animuse'/f'{path}.swift').read_text()
def ai(name): return source('AI/'+name)
def quoted(s): return re.findall(r'"([a-zA-Z0-9_]+)"',s)
def named_list(file,name):
    return quoted(re.search(r'let '+name+r' = [^\[]*\[([^\]]+)\]',ai(file)).group(1))
def cases(text, name):
    # A body may interleave static helpers between case lines (StudioCraft does),
    # so scan to the enum's closing brace and take only its top-level `case` lines.
    depth, values = 1, {}
    # Cases may also start on the `enum … {` line itself.
    first, _, rest = text[re.search(r'\benum '+name+r'\s*:[^{]*\{',text).end():].partition('\n')
    for line in [first] + rest.splitlines():
        stripped, at_top = line.split('//')[0].strip(), depth == 1
        depth += line.count('{') - line.count('}')
        if at_top and stripped.startswith('case '):
            for part in stripped[5:].split(','):
                key,_,value=part.partition('=')
                key=key.strip().rstrip(' }')
                if not key: continue
                values[key]=value.strip().strip('"').rstrip(' }') or key
        if depth <= 0: break
    assert values,name
    return values
allai='\n'.join(p.read_text() for p in sorted((root/'Animuse/AI').glob('*.swift')))
registry=[]
groups=re.findall(r'\b(Studio\w+)\.allCases.map',ai('StudioCraft').split('static let byID')[0])
for group in groups: registry.extend(cases(allai,group).values())
assert len(registry)==len(set(registry)) and 'StudioDrawing' in groups and len(groups)>=14
base=set()
for file,name in [('StudioSuite','edits'),('StudioProfessional','edits'),('StudioProduction','edits'),('StudioWork','instant'),('StudioWork','timed'),('StudioSetup','setupPresets')]:
    base.update(named_list(file,name))
scene=set(named_list('SceneActions','scenePresets'))-{'cutout'}
motion=set(re.findall(r'\.init\(name: "([a-z0-9_]+)"',source('Character/MotionLibrary').split('public static let names')[0]))
assert 'expression' in motion and 'wave' in motion
legacy=set(re.findall(r'(?m)^        "([a-z0-9_]+)"\s*:',ai('StudioBridge').split('static var documentIDs')[0]))
extras=set(named_list('StudioToolScope','extras'))
all_doc=base|scene|motion|set(registry)|{'clip','transform','recolor','raw','camera'}
specs='\n'.join(ai(f) for f in ('StudioSuite','StudioProfessional','StudioProduction','StudioWork','StudioActions'))
contracts=set(registry)|motion|legacy|{i for i in base|extras if ' '+i+':' in specs}
assert all_doc==contracts,('missing',all_doc-contracts,'extra',contracts-all_doc)
assert not set('export cutout studio_tool editor_desk project inspect_stage import'.split()) & all_doc
panels=cases(ai('StudioTool'),'StudioTool')
# One label may route several tools, e.g. `case .fbx,.fbxArt:`.
labels=source('UI/StudioHandoffSheet').split('private func destination(')[1].split('\n    private func')[0]
matched=set(re.findall(r'\.(\w+)', ' '.join(re.findall(r'case ((?:\.\w+,?\s*)+):', labels))))
assert set(panels)<=matched,set(panels)-matched
commands=cases(source('Core/EditorDesk'),'Command')
dispatch=source('App/AppModel+EditorDesk').split('func dispatchDesk(')[1]
assert all('.'+c in dispatch for c in commands)
directory=ai('StudioDirectory')
assert set(cases(ai('StudioMedia'),'Mode').values())<=set(re.findall(r'"(\w+)":',directory.split('let mediaExamples = ')[1].split('let deskExamples')[0]))
desk=set().union(*(named_list(f,'modes') for f in ['StudioTrace','StudioViewport','StudioDesk']))-{'command'}
assert desk<=set(re.findall(r'"(\w+)":',directory.split('let deskExamples = ')[1].split('let editExamples')[0]))
queries=ai('StudioDiscovery').split('static let queries = [')[1].split(']')[0]
inspections=set(re.findall(r':\s*"([a-z0-9_]+)"',queries))|{'tool_lookup','tool_contract','layer','bucket','production_filter','master_frame','point_rig','picture_qc','picture_result','picture_notes'}
assert 'swatches' in inspections
for file in ['ChatView','AIPanel']: assert 'StudioDirectoryButton(' in source('UI/'+file)
assert all(i in ai('StudioDeviceBrief') and i in directory for i in cases(ai('StudioDrawing'),'StudioDrawing').values())
index={'document':sorted(all_doc),'inspection':sorted(inspections),'command':sorted(commands.values()),'panel':sorted(panels.values()),'workspace':sorted(desk),'file':sorted(cases(ai('StudioFileDesk'),'Mode').values()),'media':sorted(cases(ai('StudioMedia'),'Mode').values())}
# docs/STAGE23-IDS.json is the frozen Stage 23 snapshot that Stage23Tests/verify.py
# diffs against Stage 22. The live index only has to extend it: later stages add
# tools, and a removal is listed here with the change that made it.
retired={'document':{'character','dressup','scene','template'},  # stock templates, 5c10e5e
         'panel':{'film'}}                                        # became film_master, cc8511a
snapshot=json.loads((root/'docs'/'STAGE23-IDS.json').read_text())
for group,ids in snapshot.items():
    assert set(ids)-set(index[group])==retired.get(group,set()), (group,sorted(set(ids)-set(index[group])))
# Prints the live index for review; the Stage 23 snapshot is never overwritten.
if '--write' in sys.argv: print(json.dumps(index,indent=2,ensure_ascii=False))
print('Source entries', {k:len(v) for k,v in index.items()},'including',len(registry),'registered director operations')
# Verify generated PNG fixtures independently of the Swift decoder.
def png(path):
    data=path.read_bytes()
    assert data[:8]==b'\x89PNG\r\n\x1a\n'
    w,h=struct.unpack('>II',data[16:24])
    raw=zlib.decompress(data[41:-16])
    assert (w,h,len(raw))==(128,100,12900)
    return [raw[129*j+1:129*(j+1)] for j in range(100)]
def patch(data,x,y): return tuple(row[x-6:x+7] for row in data[y-6:y+7])
def fit(a,b,weights):
    def centroid(v): return sum(x*w for x,w in zip(v,weights))/sum(weights)
    u,v=centroid(a),centroid(b)
    z=sum((x-u).conjugate()*(y-v)*w for x,y,w in zip(a,b,weights))/sum(abs(x-u)**2*w for x,w in zip(a,weights))
    return z,max(abs((x-u)*z+v-y) for x,y in zip(a,b))
origin=[32+48j,80+48j,32+20j,80+20j]
with tempfile.TemporaryDirectory() as folder:
    subprocess.run([sys.executable,str(root/'MotionTrackingTests/fixtures.py'),folder],check=True)
    folder=Path(folder)
    import demo
    demo.verify(folder)
    first=png(folder/'multi-0-0.png')
    for drift in [0,1]:
        errors=[]
        for i in range(8):
            data=png(folder/f'multi-{drift}-{i}.png')
            markers=[]
            for j,z in enumerate(origin):
                x,y=int(z.real),int(z.imag)
                goal=patch(first,x,y)
                found=[complex(u,v) for v in range(6,94) for u in range(6,122) if data[v-6][u-6]==goal[0][0] and patch(data,u,v)==goal]
                assert len(found)==1
                markers.append(found[0])
            _,error=fit(origin,markers,[1]*4)
            errors.append(error)
            if not drift:
                delta=complex(3*i,round(8*math.sin(i*.32)))
                assert markers==[z+delta for z in origin] and error<1e-8
        assert (max(errors)>3.5)==bool(drift)
        print('Independent 4-point PNG reference', 'drift' if drift else 'rigid', 'max error %.3f px'%max(errors))
for n in range(3,9):
    points=[complex(30*math.cos(i),25*math.sin(i)) for i in range(n)]
    for a in [-3,-1.4,0,0.47,2.9]:
        for scale in [0.3,1,1.4,4.9]:
            expected=scale*complex(math.cos(a),math.sin(a))
            z,error=fit(points,[x*expected+17-9j for x in points],[.1]+[1]*(n-1))
            assert abs(z-expected)<1e-9 and error<1e-9
# Bend tangent must agree with the derivative of the nonlinear neutral-axis map.
for k in [-.02,-.003,.003,.02]:
    def bend(x,y): return complex(math.sin(k*x)*(1-k*y)/k,2*math.sin(k*x/2)**2/k+math.cos(k*x)*y)
    for x in [-45,0,37]:
        for y in [-18,10]:
            h=1e-5
            axis=complex(math.cos(k*x),math.sin(k*x))
            assert abs((bend(x+h,y)-bend(x-h,y))/(2*h)-axis*(1-k*y))<1e-7
            assert abs((bend(x,y+h)-bend(x,y-h))/(2*h)-axis*1j)<1e-7
print('PASS 120 similarity reference transforms and 48 bend derivatives. Swift execution not covered.')
