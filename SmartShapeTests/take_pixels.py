"""Independent R15 probes. Arg 1: SMART_SHAPE_OUTPUT; optional 2: craft/R15."""
import sys, json, math, zipfile
from pathlib import Path
import numpy as np
import pixels

size = 320,192
saved = pixels.root

def phase(x):
    def cubic(z,a,b):
        return 3*(1-z)**2*z*a + 3*(1-z)*z*z*b+z**3
    lo,hi = 0.,1.
    for _ in range(45):
        m = (lo+hi)/2
        if cubic(m,.18,.70) < x: lo=m
        else: hi=m
    return cubic((lo+hi)/2,.23,.91)

def lamp_center(rgb):
    y,x=np.nonzero((rgb[:,:226,0]>110)&(rgb[:,:226,1]>60)&(rgb[:,:226,2]<130))
    assert 900 < len(y) < 1100
    return x.mean()+.5, y.mean()+.5

def check(rgb,n,edit=False):
    t=n/24
    u=abs(t-1)
    dx=(48 if edit and n<24 else 60)
    dx=(dx*phase(2*u)) if u<.5 else dx+(100-dx)*(2*u-1)
    pos=.1+.8*max(0,(u-.25)/.75)
    dy=27*(pos**3-.1**3)/(.9**3-.1**3)
    x,y=lamp_center(rgb)
    err=math.hypot(x-(100+2*t+dx),y-(68+dy))
    assert err<.24, (err,n,x,y,dx,dy)
    alpha=1-.4*u
    color=np.array([255,205,64])*alpha+np.array([10,21,48])*(1-alpha)
    assert abs(rgb[int(y),int(x)].astype(float)-color).max()<2.1
    expected=[61,139,239] if .5<=u<.875 else [244,67,54]
    assert np.array_equal(rgb[68,264],expected), (n,rgb[68,264])
    ry,rx=np.nonzero((rgb[120:,:,1]>136)&(rgb[120:,:,2]>143))
    a=math.radians(48*(1-(1-u)**3))
    tipx=90+8*u+25*math.cos(a)
    tipy=130+25*math.sin(a)
    assert math.hypot(rx.mean()+.5-tipx,ry.mean()+120.5-tipy)<.55
    return err

def probe():
    raw=pixels.html("Dial",size,range(49))
    edited=pixels.html("Dial-Edit",size,range(49))
    assert len(raw)==len(edited)==49
    err=max(check(rgb,i) for i,rgb in raw.items())
    err=max(err,max(check(rgb,i,True) for i,rgb in edited.items()))
    for n in (0,3,6,12,13,24,30,35,36,44,45,48):
        err=max(err,check(pixels.still("Dial",n,size),n))
    for n in (12,36):
        err=max(err,check(pixels.still("Dial-Edit",n,size),n,True))
    diffs=[np.count_nonzero(np.any(raw[n]!=edited[n],axis=2)) for n in range(49)]
    assert diffs[12]>500 and sum(diffs[24:])==0
    print(f"R15 OUTPUT: 98 real HTML frames + 14 standalone SVGs, independent Bezier/held cut/opacity/rig position, max center error {err:.4f}px; re-edit altered {diffs[12]}px at f12, zero differences at f24–48")

def controller(root):
    pixels.root=root
    receipt=json.loads((root/"receipt.json").read_text())
    assert receipt["state"]=="committed_in_document" and not receipt["providerVerified"]
    assert receipt["boneDelta"]==1 and receipt["tools"]==["smart_record"]*2+["smart_driver"]*3
    def document(name):
        with zipfile.ZipFile(root/(name+".animuse-pack")) as z:
            assert z.testzip() is None
            entry=next(n for n in z.namelist() if n.endswith((".animuse","project.json")))
            return json.loads(z.read(entry))
    base=document("Before"); after=document("After")
    assert base["actions"]==after["actions"] and len(base["bones"])==0 and len(after["bones"])==1
    driver=after["bones"][0]["id"]
    tracks=after["layers"][0]["smartChannels"]
    assert len(tracks)==3 and all(tr["driver"]==driver and [s["angle"] for s in tr["stops"]]==[-90,60] for tr in tracks)
    frames=pixels.html("After",size,range(25)); assert len(frames)==25
    errs=[]
    for i,rgb in frames.items():
        u=abs(i/12-1)
        y,x=np.nonzero((rgb[:,:,0]>104)&(rgb[:,:,1]>75))
        assert 1300<len(y)<1650
        err=math.hypot(x.mean()+.5-98-60*u,y.mean()+.5-88+12*u**3)
        errs.append(err)
        color=np.array([251,186,88])*(1-.4*u)+np.array([16,28,51])*.4*u
        assert abs(rgb[int(y.mean()),int(x.mean())].astype(float)-color).max()<2.1
    assert max(errs)<.3,errs
    print(f"R15 AI: confirmed chat smart_record×2 + smart_driver×3; source unchanged, 1 new dial, 3 signed tracks reopened; 25 HTML frames verified max center error {max(errs):.4f}px")

if __name__=="__main__":
    probe()
    if len(sys.argv)>2: controller(Path(sys.argv[2]).resolve())
