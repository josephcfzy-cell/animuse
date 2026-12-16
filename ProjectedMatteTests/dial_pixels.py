"""Independent dial → optical power → two silhouette integrals, no Pose data.

Pass the ANIMUSE_DIAL_MATTE_EVIDENCE directory, the StereoRender binary, a
fresh output directory and optionally the ANIMUSE_DIAL_MATTE_CHAT folder.
"""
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
chat = Path(sys.argv[4]).resolve() if len(sys.argv) > 4 else None
out.mkdir(parents=True, exist_ok=True)
w, h = 192, 128
alpha = 255 * .8 * .75 * .7 * .8 * .8 * .9
eyes = ((-1, "left"), (1, "right"))


def ideal(gain, sign):
    # The fixed focus is at 8m; the receiving plane is twice as far away.
    sigma = gain * (10 / 8 - 10 / 16)
    def integral(n, a, b):
        if sigma < .25:
            x = np.arange(n)
            return np.maximum(0., np.minimum(x+1, b)-np.maximum(x, a))
        d = sigma*math.sqrt(2)
        return np.array([.5*(math.erf((b-x-.5)/d)-math.erf((a-x-.5)/d)) for x in range(n)])
    def rectangle(z, x, y, r, b):
        shift = (w/2)*math.sqrt(3)*.19*sign*(1/9-1/z)
        return np.outer(integral(h, y, b), integral(w, x+shift, r+shift))
    return alpha * (rectangle(6, -20, 25, -3, 101)+rectangle(19, 60, 31, 81, 85))


def readback(folder, name, prefix, frames):
    source = out / (prefix+'.animuse')
    with zipfile.ZipFile(folder / (name+'.animuse-pack')) as pack:
        source.write_bytes(pack.read("project.json"))
    dest = source.with_suffix('.zip')
    status = subprocess.run([str(cli),str(source),str(dest),"--transparent",
                             "--range",f"{min(frames)}:{max(frames)}"],
                            check=True,capture_output=True,text=True)
    assert json.loads(status.stdout)["images"] == 2*(max(frames)+1-min(frames))
    with zipfile.ZipFile(dest) as zipf:
        assert zipf.testzip() is None
        info = json.loads(zipf.read("stereo.json"))
        assert (info["baselineMM"],info["convergenceM"],info["layout"]) == (380,9,"pair")
        def decode(frame, side):
            path = f"{side}/frame_{frame:08d}.tiff"
            return np.asarray(Image.open(io.BytesIO(zipf.read(path))).convert("RGBA"), dtype=np.int16)
        return {(f,s):decode(f,eye) for f in frames for s,eye in eyes}


peak, control, samples, agent, rays, eyes_proved = 0., 0., 0, 0, 0, 0
for kind in ("parallel", "pinhole"):
    frames = range(13)
    opened = readback(fixtures, kind+"-open",kind+"-open",frames)
    closed = readback(fixtures, kind+"-close",kind+"-close",frames)
    if chat:
        for suffix in ("chat","agent"):
            live = readback(chat,kind+"-"+suffix,kind+"-"+suffix,frames)
            for key,pixels in opened.items():
                assert np.array_equal(pixels,live[key]), (kind,key,suffix)
                agent += 1
    for direction, plates in [("open",opened), ("close",closed)]:
        for f in frames:
            gain = 2*(f if direction=="open" else 12-f)
            for s,_ in eyes:
                pixels = plates[f,s]
                a = pixels[:,:,3]
                target = ideal(gain,s)
                neg = ideal(gain,-s)
                reliable = np.abs(target-neg) >= 10
                assert np.all(np.abs(a-target)[reliable] < np.abs(a-neg)[reliable]), "wrong eye"
                eyes_proved += int(reliable.sum())
                assert not pixels[:,:,1:3].any() and np.all(pixels[a>5,0] >= 252), "source RGB leaked"
                err = np.max(np.abs(a-target))
                peak = max(peak,err)
                assert err <= 4.5, (kind,direction,f,s,err)
                samples += a.size
                if gain == 24:
                    assert a[64,1] > 6, "exterior contribution was dropped at peak blur"
                if not gain:
                    assert a[64,1] == 0, "residual overscan from another frame"
                assert np.array_equal(opened[f,s],closed[12-f,s]), "opening and reversed closing must match"
            control = max(control,float(np.max(np.abs(plates[f,1][:,:,3]-plates[0,1][:,:,3]))))
        shutter = readback(fixtures,kind+"-"+direction+"-shutter",kind+"-"+direction+"-shutter",[0,1,2])
        for f in [0,1,2]:
            for s,_ in eyes:
                # 360° exposure, eight equally weighted midpoint rays; the
                # first half of frame zero clamps to the beginning of the take.
                times = np.maximum(0, f-.5+(np.arange(8)+.5)/8)
                g = 2*times if direction=="open" else 24-2*times
                target = np.mean([ideal(gain,s) for gain in g],axis=0)
                err = np.max(np.abs(shutter[f,s][:,:,3]-target))
                assert err <= 4.5, (kind,direction,"shutter",f,s,err)
                peak = max(peak,err)
                rays += target.size
assert control > 30 and eyes_proved > 10_000
print(f"PASS {samples} stereo TIFF + {rays} shutter alpha samples; max error {peak:.3f}/255; "
      f"{eyes_proved} wrong-eye controls, frozen-dial difference {control:.0f}/255; "
      f"{agent} matching saved chat/Agent TIFFs. Reference raster, not Metal.")
