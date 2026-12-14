"""Deterministic native document for matching the same four measured patches as the tests."""
from pathlib import Path
import base64, copy, json, math, uuid, zipfile, tempfile, sys, subprocess
root=Path(__file__).resolve().parents[1]
path=root/'Examples/Stage22/FourPoints.animuse-pack'
def uid(name): return str(uuid.uuid5(uuid.NAMESPACE_URL,'animuse/stage22/'+name)).upper()
def create(folder):
    p=json.loads((root/'FrameBatchTests/Transfer.animuse').read_text())
    base=p['layers'][0]
    p.pop('layerComps')
    p.update(name='四点跟踪与色板',canvasWidth=640,canvasHeight=500,duration=2,fps=24,
             backgroundHex='#121926',transparentBackground=False,bones=[],layers=[],assets=[])
    p['swatchBook']={'selected':'试色','palettes':[{'name':'试色','colors':['#FE675C','#D3EAFE','#14D0B5']}]}
    def layer(name,kind,x,y,order,tags):
        l=copy.deepcopy(base)
        l.pop('art')
        for tr in l['anim'].values():tr['keys']=[]
        l.update(id=uid(name),name=name,kind=kind,pivot={'x':x,'y':y},tags=tags,order=order,boundBoneIDs=[],
                 bounds={'minX':0,'minY':0,'maxX':640,'maxY':500})
        return l
    sequence=layer('序列','switchLayer',320,250,0,['sequence','frames'])
    for i in range(8):
        name=f'底图{i+1}'
        png=base64.b64encode((folder/f'multi-0-{i}.png').read_bytes()).decode('ascii')
        asset=dict(id=uid('png'+str(i)),name=name,pngBase64=png)
        p['assets'].append(asset)
        child=layer(name,'image',320,250,0,['frame'])
        child.update(parentID=sequence['id'],assetID=asset['id'])
        sequence['childIDs'].append(child['id'])
        sequence['anim']['switchIndex']['keys'].append(dict(id=uid('key'+str(i)),value=i,time=i/4,easing='linear'))
        p['layers'].append(child)
    p['layers'].append(sequence)
    star=layer('星','vector',256,345,10,[])
    points=[]
    for i in range(10):
        r=74 if i%2==0 else 34
        points.append(dict(x=round(256+math.sin(math.pi*i/5)*r,5),y=round(345-math.cos(math.pi*i/5)*r,5)))
    b={}
    for axis in ['x','y']:
        values=[v[axis] for v in points]
        b['min'+axis.upper()]=min(values)-3
        b['max'+axis.upper()]=max(values)+3
    commands=[{'line' if i else 'move':{'_0':v}} for i,v in enumerate(points)]+[{'close':{}}]
    star.update(bounds=b,art={'bounds':b,'shapes':[dict(fillHex='#14D0B5',strokeHex='#D3EAFE',strokeWidth=4,commands=commands,opacity=1)]})
    p['layers'].append(star)
    return p
def verify(folder,write=False):
    p=create(folder)
    if write:
        with zipfile.ZipFile(path,'w') as pack:
            pack.writestr(zipfile.ZipInfo('project.json'),json.dumps(p,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode())
    with zipfile.ZipFile(path) as pack:
        assert pack.namelist()==['project.json'] and not pack.testzip()
        actual=json.loads(pack.read('project.json'))
    def raster(data):
        png=base64.b64decode(data,validate=True)
        import zlib
        return png[16:29], zlib.decompress(png[41:-16])
    for a,b in zip(p['assets'],actual['assets']):
        assert raster(a.pop('pngBase64'))==raster(b.pop('pngBase64'))
    assert p==actual and len(p['assets'])==8 and len(p['layers'])==10
    print('PASS sample pack structure, IDs and 8 embedded reference pictures')
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run([sys.executable,str(root/'MotionTrackingTests/fixtures.py'),folder],check=True)
        verify(Path(folder),'--write' in sys.argv)
