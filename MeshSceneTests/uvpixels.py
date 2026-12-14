"""Ray-plane intersections computed directly; no production rasterizer or GPU."""
import base64, binascii, io, json, sys, zipfile
from pathlib import Path
import numpy as np
from PIL import Image

root = Path(sys.argv[1])

def images(name):
    with zipfile.ZipFile(root / (name+".animuse-pack")) as z:
        assert z.testzip() is None
        p = json.loads(z.read("project.json"))
    artwork = {l['id']:l for l in p['layers']}
    frames = {a['id']:a['pngBase64'] for a in p['assets']}
    group = next(l for l in artwork.values() if 'meshStage' in l)
    stage = group['meshStage']
    html = (root / (name+".html")).read_text()
    for i,child in enumerate(group['childIDs']):
        s = frames[artwork[child]['assetID']]
        raw = base64.b64decode(s,validate=True)
        assert s in html and binascii.crc32(raw) == stage['checksums'][i]
        im = Image.open(io.BytesIO(raw))
        assert im.size == (192,192) and im.mode == 'RGBA'
        yield np.array(im,dtype=float)

N=192
Y,X = np.indices((N*2,N*2))
R = np.stack([((X+.5)/(N*2)-.5)/1.22,(.5-(Y+.5)/(N*2))/1.22,-np.ones_like(X)],axis=-1)
EYE=np.array([0.,0.,3.])

def pose(points,yaw):
    c,s=np.cos(np.radians(yaw)),np.sin(np.radians(yaw))
    return points @ np.array([[c,0,-s],[0,1,0],[s,0,c]])

def ray(pts):
    a,b,c=pts
    n=np.cross(b-a,c-a)
    z=np.dot(a-EYE,n)/np.einsum("ijk,k->ij",R,n)
    hits=EYE+z[...,None]*R
    basis=np.stack([b-a,c-a,n])
    weights=np.einsum("ijk,kl->ijl",hits-a,np.linalg.inv(basis))
    v,w=weights[...,0],weights[...,1]
    inside=(v>1e-8)&(w>1e-8)&(v+w<1-1e-8)&(z>0.05)
    return inside,z,np.stack([1-v-w,v,w],axis=-1)

def resolve(samples):
    return samples.reshape(N,2,N,2,*samples.shape[2:]).mean(axis=(1,3))

def texture(uv):
    # 32x32 RGBA ramp. Wrap negative as well as positive neighbours.
    coord=np.stack([uv[...,0],1-uv[...,1]],axis=-1)*32-0.5
    p=np.floor(coord).astype(int)
    d=coord-p
    result=np.zeros((*p.shape[:2],3))
    for i,j in [(0,0),(1,0),(0,1),(1,1)]:
        x=(p[...,0]+i)%32; y=(p[...,1]+j)%32
        colors=np.stack([8*x,8*y,np.where((x//4+y//4)%2==0,32,217)],axis=-1)
        w=(d[...,0] if i else 1-d[...,0])*(d[...,1] if j else 1-d[...,1])
        result += colors*w[...,None]
    return np.floor(result+0.5)

def verifyUV(name,near):
    shots=list(images(name)); frames=len(shots)
    assert frames in (2,7), frames
    count=[0,0]; worst=0
    for f,img in enumerate(shots):
        phase=f/(frames-1)
        points=np.array([[-1,-1,0],[1,-1,0],[1,1,0],[-1,1,0]])/np.sqrt(2)
        points[2] += np.array([0,.1,.23])*phase
        world=pose(points,-28+62*phase)
        for index,(corners,uv) in enumerate([([0,1,2],[[0,0],[.44,0],[.44,1]]),([0,2,3],[[.56,0],[1,1],[.56,1]])]):
            mask,z,weights=ray(world[corners])
            valid=resolve((mask & (z>near+1e-8)).astype(float)) == 1
            uv=np.array(uv)
            uvpoint=np.einsum('ijk,kl->ijl',weights,uv)
            c,s=np.cos(np.radians(7)),np.sin(np.radians(7))
            uvpoint = ((uvpoint-.5)*np.array([1.6,.9]))@np.array([[c,s],[-s,c]]) + [.67,.5]
            colors=resolve(texture(uvpoint))
            if not valid.any(): continue
            assert np.all(img[...,3][valid]==166), (f,index,'alpha')
            err=np.abs(colors[valid]-img[...,:3][valid])
            assert err.max() <= .501, (name,f,index,err.max())
            count[index] += valid.sum(); worst=max(worst,err.max())
    assert min(count)>900
    print(f"PASS C07 rays {name}: {frames} reopened PNGs vs HTML+CRC, independently intersected face pixels {count[0]} + {count[1]}, max error {worst:.3f}/255.")

def pane(yaw,scale=1):
    p=pose(np.array([[-1,-1,0],[1,-1,0],[1,1,0],[-1,1,0]])*scale/np.sqrt(2),yaw)
    n = np.cross(p[1]-p[0],p[2]-p[0])
    z = np.dot(p[0]-EYE,n)/np.einsum("ijk,k->ij",R,n)
    hit = pose(EYE+R*z[...,None],-yaw)
    return np.max(np.abs(hit[...,:2]),axis=-1)<scale/np.sqrt(2)-1e-8,z

def glass(name,backed):
    shot,=images(name)
    red,zr=pane(36); blue,zb=pane(-36); green,zg=pane(0,.65)
    inter=red&blue
    if backed: inter &= green
    valid=resolve(inter.astype(float)) == 1
    r,b=round(157*.61)/255,round(219*.72)/255
    if backed:
        # Green sits halfway between two intersecting pieces of glass.
        left=np.array([r,1-r,0,1]); right=np.array([0,1-b,b,1])
    else:
        alpha=r+b*(1-r)
        left=np.array([r/alpha,0,b*(1-r)/alpha,alpha])
        right=np.array([r*(1-b)/alpha,0,b/alpha,alpha])
    predicted=255*resolve(np.where((zr<zb)[...,None],left,right))
    err=np.abs(shot[valid]-predicted[valid])
    assert valid.sum()>2500 and err.max() < .501, (name,valid.sum(),err.max())
    print(f"PASS C07 depth {name}: {valid.sum()} pixel intersections, measured vs analytic source-over, max error {err.max():.3f}/255.")

if len(sys.argv)>2 and sys.argv[2]=="--ai":
    verifyUV("Accepted",.05)
else:
    verifyUV("islands",.05)
    verifyUV("clipuv",3.05)
    glass("glass",False); glass("backed",True)
    assert len(list(images("box")))==1
