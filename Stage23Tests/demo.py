"""Generate deterministic draft fixture, using the app's existing sample schema."""
import pathlib,json,zipfile,uuid,base64,zlib,struct,copy
root=pathlib.Path(__file__).resolve().parents[1]
output=root/'Examples/Stage23/Production.animuse-pack'
def identity(name): return str(uuid.uuid5(uuid.NAMESPACE_URL,'animuse/stage23/'+name)).upper()
def make():
    with zipfile.ZipFile(root/'Examples/Stage22/FourPoints.animuse-pack') as z:
        p=json.loads(z.read('project.json'))
    model=p['layers'][-1]
    p.update(name='制作流程练习',canvasWidth=360,canvasHeight=260,layers=[],assets=[],duration=2,fps=24,backgroundHex='#121D33')
    def rect(x,y,w,h): return dict(minX=x-w/2,minY=y-h/2,maxX=x+w/2,maxY=y+h/2)
    def layer(name,x,y,w,h,color):
        b=rect(x,y,w,h)
        l=copy.deepcopy(model)
        l.update(name=name,id=identity(name),order=len(p['layers']),bounds=b,pivot=dict(x=x,y=y))
        shape=l['art']['shapes'][0]
        pts=[(b['minX'],b['minY']),(b['maxX'],b['minY']),(b['maxX'],b['maxY']),(b['minX'],b['maxY'])]
        cmds=[{'line' if i else 'move':{'_0':dict(x=x,y=y)}} for i,(x,y) in enumerate(pts)]+[{'close':{}}]
        shape.update(fillHex=color,commands=cmds,strokeWidth=3)
        if name=='红绸':shape.pop('strokeHex');shape['strokeWidth']=0
        l['art']['bounds']=b
        p['layers'].append(l)
        return l
    layer('星',100,85,120,90,'#176BB6')
    layer('红绸',259,77,114,68,'#F64B61')
    layer('云',92,196,98,38,'#38D3C4')
    layer('月',218,196,46,46,'#FFBD59')
    def chunk(name,data):
        return struct.pack('>I',len(data))+name+data+struct.pack('>I',zlib.crc32(name+data))
    rows=[]
    for y in range(32):
        row=[0]
        for x in range(32):
            person=((x-16)**2+(y-6)**2<22 or (11<=x<=21 and 10<=y<=20) or (3<=x<=29 and 11<=y<=13) or (20<=y<=29 and (11<=x<=14 or 18<=x<=21)))
            row+=([244,153,183,255] if person else [0]*4)
        rows.append(bytes(row))
    png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',32,32,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(b''.join(rows),9))+chunk(b'IEND',b'')
    asset=dict(id=identity('texture'),name='纹理',pngBase64=base64.b64encode(png).decode())
    p['assets']=[asset]
    img=layer('纹理',300,192,68,68,'#FFFFFF')
    img.pop('art');img.update(kind='image',assetID=asset['id'])
    return p
if __name__=='__main__':
    with zipfile.ZipFile(output,'w') as z:z.writestr(zipfile.ZipInfo('project.json'),json.dumps(make(),ensure_ascii=False,sort_keys=True,separators=(',',':')).encode())
