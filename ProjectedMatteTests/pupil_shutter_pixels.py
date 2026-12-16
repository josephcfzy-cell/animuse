"""Independent joint shutter/pupil iris integration; actual TIFF readback, not Pose data."""
from pathlib import Path
import io
import json
import math
import subprocess
import sys
import zipfile

import numpy as np
from PIL import Image

fixtures, stereo, out = (Path(s).resolve() for s in sys.argv[1:4])
mono = Path(sys.argv[4]).resolve() if len(sys.argv) == 5 else None
out.mkdir(parents=True, exist_ok=True)
w,h = 128,112
level = 255*.8*.7*.9*.85
depths = [2.5,8,14]
boxes = [(12,14,78,90),(46,36,118,108),(20,11,91,98)]


def taps():
    a = math.radians(27)
    rotate = np.array([[math.cos(a),-math.sin(a)],[math.sin(a),math.cos(a)]])
    shape = rotate @ np.diag([math.sqrt(1.65),1/math.sqrt(1.65)])
    verts = np.r_[np.exp(1j*np.arange(3)*2*math.pi/3),1]
    r = []
    for p,q in zip(verts[:-1],verts[1:]):
        for i in range(3):
            for j in range(3-i):
                for k in range(1,3 if i+j < 2 else 2):
                    c = ((3*i+k)*p+(3*j+k)*q)/9
                    r.append(shape @ [c.real,c.imag])
    return r


rays = taps()


def clamp(t, f, cut):
    lo = 2 if cut and f >= 2 else 0
    hi = 2-1e-12 if cut and f < 2 else 4-1e-12
    return np.clip(t,lo,hi)


def quadrature(frame, rolling, cut):
    # 4 quantiles of a triangular shutter 1 frame wide, shifted +1/8.
    q = (np.arange(4)+.5)/4
    quantiles = np.where(q < .5,np.sqrt(q/2),1-np.sqrt((1-q)/2))
    ts = frame + .125 - .5 + quantiles
    if not rolling:
        return [(t,np.ones(h)/len(ts)) for t in clamp(ts,frame,cut)]
    scan = -.625
    step = abs(scan)/4
    nodes = np.unique(clamp(np.r_[ts,ts[0]-step,ts[0]-2*step,ts[-1]+step,ts[-1]+2*step],frame,cut))
    dt = ((np.arange(h)+.5)/h-.5)*scan
    weights = np.zeros((len(nodes),h))
    # Independently evaluate all row offsets, then use a piecewise linear
    # interpolation on the declared set of globally shared camera stamps.
    for t in ts:
        s = clamp(t+dt,frame,cut)
        for j in range(h):
            k = min(len(nodes)-1,np.searchsorted(nodes,s[j],side='left'))
            if k == 0 or nodes[k] <= s[j]:
                weights[k,j] += .25
            else:
                u = (s[j]-nodes[k-1])/(nodes[k]-nodes[k-1])
                weights[k-1,j] += .25*(1-u)
                weights[k,j] += .25*u
    assert np.max(np.abs(weights.sum(axis=0)-1)) < 1e-12
    return list(zip(nodes,weights))


def layer(box,z,frame_time,local_x,eye,tap):
    stop = 1.3 + 6.7*min(1,frame_time/2)
    # Signed circle of confusion, calibrated to the authored focal length,
    # sensor width and fixed 5 m focus. Eye convergence is independent.
    radius = w*200**2*(1-5/z)/(2*stop*16*(5000-200))
    stereo_shift = w*math.sqrt(3)/2*.19*eye*(1/7-1/z)
    x1,y1,x2,y2 = box
    x = local_x + stereo_shift + radius*tap[0]
    y = radius*tap[1]
    def area(a,b,n):
        i = np.arange(n)
        return np.clip(np.minimum(b,i+1)-np.maximum(a,i),0,1)
    return area(y1+y,y2+y,h)[:,None]*area(x1+x,x2+x,w)[None,:]


def alpha(frame,eye,rolling,*,active=True,cut=True,hold=None):
    if hold is None:
        hold = rolling
    schedule = quadrature(frame,rolling,cut) if active else [(frame,np.ones(h))]
    pixels = np.zeros((h,w))
    for t,weight in schedule:
        offsets = [9*t,-4*(frame if hold else t),0]
        for tap in rays:
            a,b,c = [layer(box,z,t,x,eye,tap) for box,z,x in zip(boxes,depths,offsets)]
            pixels += (a*b*c)*weight[:,None]
    return pixels * (level/len(rays))


def stereo_frames(name):
    source = fixtures/(name+".animuse")
    path = out/(name+".zip")
    args = [str(stereo),str(source),str(path),"--transparent"]
    result = subprocess.run(args,capture_output=True,text=True,check=True)
    assert json.loads(result.stdout)["images"] == 8
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None
        manifest = json.loads(archive.read("stereo.json"))
        assert manifest["exposure"]["pupilSampling"] == "joint_time_and_pupil_linear_premultiplied"
        assert manifest["exposure"]["pupilRaysPerPose"] == 27
        assert manifest["exposure"]["sourceFrameRate"] == [24,1]
        return {(n,eye):np.asarray(Image.open(io.BytesIO(archive.read(f"{label}/frame_{n:08d}.tiff"))).convert("RGBA"),dtype=np.int16)
                for n in range(4) for label,eye in [("left",-1),("right",1)]}


def mono_frames(name):
    src = fixtures/(name+".animuse")
    folder = out/"mono"
    raws = subprocess.run([str(mono),"--output",str(folder),"--format","tiff","--transparent",str(src)],
                           capture_output=True,text=True,check=True)
    archives = [p for p in folder.glob("*.zip") if name in p.name]
    assert len(archives) == 1, raws.stdout
    with zipfile.ZipFile(archives[0]) as z:
        names = sorted(p for p in z.namelist() if p.endswith(".tiff"))
        assert len(names) == 4
        return {(i,0):np.asarray(Image.open(io.BytesIO(z.read(p))).convert("RGBA"),dtype=np.int16) for i,p in enumerate(names)}


samples = 0
worst = 0
controls = {"no cut":0,"no hold":0,"wrong eye":0,"still pupil":0,"wrong row clock":0}
proofs = []
for lens in ("parallel","pinhole"):
    for method in ("global","rolling"):
        name = f"{lens}-{method}"
        proofs.append((name,stereo_frames(name)))
        if mono and lens == "pinhole":
            proofs.append((name,mono_frames(name)))
for name, images in proofs:
    rolling = name.endswith("rolling")
    for (frame,eye), pixels in images.items():
        a = pixels[:,:,3]
        expected = alpha(frame,eye,rolling)
        err = float(np.max(np.abs(a-expected)))
        assert err < 4, (name,frame,eye,err)
        assert not pixels[:,:,1:3].any() and np.min(pixels[a>5,0]) >= 252
        samples += a.size
        worst = max(worst,err)
        options = [("no cut",alpha(frame,eye,rolling,cut=False)),
                   ("still pupil",alpha(frame,eye,rolling,active=False)),
                   ("wrong eye",alpha(frame,-eye,rolling))]
        if rolling:
            options += [("no hold",alpha(frame,eye,True,hold=False)),
                        ("wrong row clock",alpha(frame,eye,False,hold=True))]
        for key,bad in options:
            controls[key] = max(controls[key],float(np.max(np.abs(a-bad))))
assert all(n > 4 for n in controls.values()), controls
print(f"PASS {samples} joint iris×time TIFF alpha samples, peak {worst:.3f}/255; " +
      ", ".join(f"{label} {value:.1f}/255" for label,value in controls.items()) +
      f"; mono images {8 if mono else 0}. Reference raster, not Metal.")
