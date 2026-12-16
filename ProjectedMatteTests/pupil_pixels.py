"""Compare delivered TIFFs with independent 3-sheet, 2-matte thin-lens rays."""
from pathlib import Path
import io
import json
import math
import subprocess
import sys
import zipfile

import numpy as np
from PIL import Image

fixtures, cli, out = (Path(p).resolve() for p in sys.argv[1:4])
out.mkdir(parents=True, exist_ok=True)
w, h = 128, 112
paper = [(2.5, (12,14,78,90)), (8., (46,36,118,108)), (14., (20,11,91,98))]
strength = .8 * .7 * .9 * .85 * 255
eyes = [(-1, "left"), (1, "right")]


def pupil(blades):
    # Independently subdivide a disk into equal-area annular sectors.
    # For the triangle, use barycentric cell centroids of 9 equally
    # sized triangles inside each center-to-edge sector.
    phi = 27 * math.pi / 180
    rotation = np.array([[math.cos(phi), -math.sin(phi)],
                         [math.sin(phi), math.cos(phi)]])
    transform = rotation @ np.diag([math.sqrt(1.65),1/math.sqrt(1.65)])
    points = []
    if blades == 0:
        for ring, cells in enumerate((4,12,20)):
            a,b = ring/3, (ring+1)/3
            radial = np.sinc(1/cells) * (2/3) * (b**3-a**3)/(b*b-a*a)
            for i in range(cells):
                angle = 2*math.pi*(i+ring*3/8)/cells
                points.append(radial*np.array([math.cos(angle),math.sin(angle)]))
    else:
        polygon = [np.array([math.cos(th),math.sin(th)]) for th in (0,2*math.pi/3,4*math.pi/3)]
        for u,v in zip(polygon, polygon[1:]+polygon[:1]):
            for i in range(3):
                for j in range(3-i):
                    points.append(((3*i+1)*u+(3*j+1)*v)/9)
                    if i+j<2:
                        points.append(((3*i+2)*u+(3*j+2)*v)/9)
    return [transform @ p for p in points]


def rect(bounds):
    x,y,r,b = bounds
    def coverage(n,a,b):
        i = np.arange(n)
        return np.maximum(0,np.minimum(i+1,b)-np.maximum(i,a))
    return np.outer(coverage(h,y,b),coverage(w,x,r))


def oracle(blades, eye, fstop, model="full"):
    taps = pupil(blades)
    f, focus, sensor = 200., 5., 16.
    # Diameter on the sensor and its signed transverse direction, derived
    # independently from object and focus inverse distances in mm.
    def sheet(z, bounds, tap):
        stereo = math.sqrt(3) * w/2 * eye*.19 * (1/7-1/z)
        diameter = (f*f * abs(z-focus)*1000 /
                    (fstop * (1000*z) * (1000*focus-f)))
        signed_radius = (1 if z>focus else -1) * diameter/2 * w/sensor
        ax,ay = (signed_radius*np.asarray(tap))
        return rect(np.asarray(bounds)+np.array([ax+stereo,ay,ax+stereo,ay]))
    if model == "receiver":
        vals = [(sheet(z, bounds, tap if i==2 else (0,0)))
                for tap in taps for i,(z,bounds) in enumerate(paper)]
        return strength * np.mean(np.prod(np.asarray(vals).reshape(-1,3,h,w),axis=1),axis=0)
    rows = [[sheet(z,bounds,tap) for z,bounds in paper] for tap in taps]
    arr = np.asarray(rows)
    if model == "marginals":
        return strength * np.prod(arr.mean(axis=0),axis=0)
    return strength * np.prod(arr,axis=1).mean(axis=0)


def read(path, options=()):
    src = fixtures / (path+".animuse")
    target = out / (path+("-swapped" if options else "")+".zip")
    result = subprocess.run([str(cli),str(src),str(target),"--transparent",*options],
                            check=True,capture_output=True,text=True)
    assert json.loads(result.stdout)["images"] == 6
    with zipfile.ZipFile(target) as z:
        assert z.testzip() is None
        manifest = json.loads(z.read("stereo.json"))
        assert manifest["swapEyes"] == bool(options) and manifest["convergenceM"] == 7
        return {(n, side):np.asarray(Image.open(io.BytesIO(z.read(f"{label}/frame_{n:08d}.tiff"))).convert("RGBA"),dtype=np.int16)
                for n in range(3) for side,label in eyes}

worst = samples = 0
controls = {"freeze":0.,"wrong-eye":0.,"independent mask average":0.,"receiver-only":0.}
stored = {}
for lens in ("parallel","pinhole"):
    for blades in (0,3):
        name = f"{lens}-{blades}"
        rays = read(name)
        if (lens,blades) == ("pinhole",3):
            swapped = read(name,("--swap",))
            assert all(np.array_equal(rays[n,-s],a) for (n,s),a in swapped.items())
        stored[lens,blades] = rays
        for (n,side), pixels in rays.items():
            a = pixels[:,:,3]
            stop = 1.3 + 6.7*n/2
            expected = oracle(blades,side,stop)
            err = np.max(np.abs(a-expected))
            assert err < 5, (name,n,side,err)
            assert not pixels[:,:,1:3].any() and np.min(pixels[a>4,0]) >= 253
            worst = max(worst,err); samples += a.size
            if n==0:
                controls["wrong-eye"] = max(controls["wrong-eye"], float(np.max(np.abs(a-oracle(blades,-side,stop)))))
                controls["independent mask average"] = max(controls["independent mask average"], float(np.max(np.abs(a-oracle(blades,side,stop,"marginals")))))
                controls["receiver-only"] = max(controls["receiver-only"], float(np.max(np.abs(a-oracle(blades,side,stop,"receiver")))))
            if n==2:
                controls["freeze"] = max(controls["freeze"], float(np.max(np.abs(a-oracle(blades,side,1.3)))))
for blades in (0,3):
    for key,a in stored["parallel",blades].items():
        b = stored["pinhole",blades][key]
        assert np.max(np.abs(a[:,:,3]-b[:,:,3])) <= 2
assert all(value > 9 for value in controls.values()), controls
print(f"PASS {samples} alpha samples, max error {worst:.3f}/255; controls: " +
      ", ".join(f"{k}={v:.1f}" for k,v in controls.items()) + ". Not Metal.")
