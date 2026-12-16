"""Independent moving-rectangle and time-integral oracle for real CLI outputs.

Usage: temporal_pixels.py FIXTURE_FOLDER ANIMUSE_RENDER OUTPUT_FOLDER [CHAT_AGENT_FOLDER]
Fixtures: ANIMUSE_TEMPORAL_MATTE_EVIDENCE=FIXTURE_FOLDER bash ProjectedMatteTests/run.sh
"""
from functools import lru_cache
import hashlib
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import wave
import zipfile

import numpy as np
from PIL import Image

FIXTURES, CLI, OUT = map(lambda p: Path(p).resolve(), sys.argv[1:4])
AGENT = Path(sys.argv[4]).resolve() if len(sys.argv) > 4 else None
OUT.mkdir(parents=True, exist_ok=True)
W, H = 192, 128
COLORS = np.array([[192, 64, 18], [22, 76, 205], [240, 160, 32]]) / 255.
WEIGHT = .75 * .7 * .8 * .8 * .9
CUT = 7.
RANGES = {
    "agent-target": (0, 12), "box": (0, 12), "sine": (3, 8),
    "scan-down": (3, 8), "scan-up": (3, 8), "grain": (0, 4),
    "instant": (0, 12), "no-markers": (7, 7), "no-exterior": (0, 0),
    "sharp": (4, 4)
}


def decode(e):
    return np.where(e <= .04045, e / 12.92, ((e+.055)/1.055)**2.4)


def encode(e):
    return np.where(e <= .0031308, 12.92*e, 1.055*np.maximum(0,e)**(1/2.4)-.055)


def rgba_linear(prgba):
    a = prgba[:,:,3:]
    straight = np.divide(prgba[:,:,:3], a, out=np.zeros_like(prgba[:,:,:3]), where=a>0)
    return np.concatenate((encode(straight)*a, a), axis=-1)


def curve(f, values):
    return (np.interp(f, [0,6], values[:2]) if f < CUT
            else np.interp(f,[CUT,14],values[2:]))


@lru_cache(maxsize=85)
def picture(label, time, fixed_local, scale, sharp, no_exterior, linear):
    pan = curve(time,[96,91.5,104,100])-96
    zoom = curve(time,[1,1.08,.96,1.05])
    focus = curve(time,[7.5,10.5,5.5,11])
    sigma = 0 if sharp else scale * zoom * min(36, 24 * abs(10/16 - 10/focus))
    width, height = round(W*scale), round(H*scale)
    rows, cols = np.arange(height)+.5, np.arange(width)+.5
    local = time if fixed_local is None else fixed_local

    def vol(q, lo, hi):
        if sigma < .25:
            return np.maximum(0, np.minimum(q+.5,hi)-np.maximum(q-.5,lo))
        d = math.sqrt(2) * sigma
        return np.array([.5*(math.erf((hi-s)/d)-math.erf((lo-s)/d)) for s in q])

    def rectangle(z, l,t,r,b, dx):
        shift = dx - pan * (10/z if label=="pinhole" else 1)
        x = lambda a: (W*.5 + (a+shift-W*.5)*zoom)*scale
        y = lambda a: (H*.5 + (a-H*.5)*zoom)*scale
        return np.outer(vol(rows,y(t),y(b)), vol(cols,x(l),x(r)))

    outside = (0 if no_exterior else
               curve(local,[.8,.61,.74,.88]) * rectangle(6,-20,25,-3,101,curve(local,[0,36,-14,12])))
    inside = .8 * rectangle(19,60,31,81,85,curve(time,[0,66,-12,15]))
    a = np.expand_dims(WEIGHT*(outside+inside),-1)
    c = COLORS[0 if time < 4.25 else (1 if time < CUT else 2)]
    return np.concatenate((a*(decode(c) if linear else c),a),axis=-1)


def response(label, variant, frame, scale=1, *, ideal_scan=False, linear=True):
    hold = variant in {"agent-target","no-markers","no-exterior","sharp"}
    shots = variant!="no-markers"
    scan = {"scan-up":-.75,"scan-down":.75}.get(variant,0.)
    n = 12
    if variant in {"instant","grain"}:
        stamps = np.array([float(frame)]); n = 1
    else:
        midpoints = (np.arange(n)+.5)/n
        if hold:
            phase = np.where(midpoints < .5, np.sqrt(midpoints/2), 1-np.sqrt((1-midpoints)/2))
            stamps = frame - .375 + phase - .5
        elif variant=="box":
            stamps = frame + midpoints - .5
        else:
            # 360° sine transmission, window starts at output frame.
            stamps = frame + np.arccos(1-2*midpoints)/math.pi
    lo = 0 if frame<CUT or not shots else CUT
    hi = np.nextafter(CUT,0) if frame<CUT and shots else np.nextafter(24.,0)
    clamp = lambda times: np.clip(times,lo,hi)

    def ray(t):
        return picture(label,float(t),frame if hold else None,scale,
                       variant=="sharp",variant=="no-exterior",linear)

    if not scan:
        result = np.mean([ray(t) for t in clamp(stamps)],axis=0)
    else:
        height = round(H*scale)
        extra = np.linspace(abs(scan)/(2*math.ceil(n/2)),abs(scan)/2,math.ceil(n/2))
        nodes = np.unique(clamp(np.r_[stamps[0]-extra,stamps,stamps[-1]+extra]))
        exposures = np.array([ray(t) for t in nodes])
        result = np.zeros_like(exposures[0])
        for row in range(height):
            actual = clamp(stamps + (((row+.5)/height)-.5)*scan)
            if ideal_scan:
                result[row] = np.mean([ray(t)[row] for t in actual],axis=0)
                continue
            for t in actual:
                # Piecewise-linear row reconstruction on the bounded ray grid.
                right = min(len(nodes)-1,np.searchsorted(nodes,t))
                left = max(0,right-1)
                f = (t-nodes[left])/(nodes[right]-nodes[left]) if nodes[right]>nodes[left] else 0
                result[row] += ((1-f)*exposures[left,row]+f*exposures[right,row])/n
    return 255 * (rgba_linear(result) if linear else result)


def run(args, folder, *, failure=False):
    result = subprocess.run([str(CLI),"--output",str(folder),*map(str,args)],check=False,
                            capture_output=True,text=True)
    lines = [json.loads(r) for r in result.stdout.splitlines()]
    assert result.returncode == int(failure), (result.stderr,lines)
    assert all(x["ok"] != failure for x in lines) and lines, lines
    return lines


def stills(pack, first, last, destination, scale=1):
    row, = run(["--format","tiff","--range",f"{first}:{last}","--scale",scale,
                "--transparent",pack],destination)
    assert (row["first"],row["last"],row["frameClock"],row["images"]) == (first,last,"24",last-first+1)
    output = destination/row["output"]
    with zipfile.ZipFile(output) as z:
        assert z.testzip() is None
        frames = sorted(n for n in z.namelist() if n.endswith(".tiff"))
        assert len(frames) == row["images"]
        pixels = np.array([np.asarray(Image.open(io.BytesIO(z.read(n))).convert("RGBA"),
                                      dtype=np.float64) for n in frames])
    return pixels, output


def require_svg_refusal(pack, destination):
    row, = run(["--format","svg","--range","0:2",pack],destination,failure=True)
    assert "快门" in row["error"] and not list(destination.iterdir()), row


def pregamma(image):
    return np.concatenate((image[:,:,:3]*image[:,:,3:]/255, image[:,:,3:]), axis=-1)


def zip_data(path):
    with zipfile.ZipFile(path) as z:
        return [z.read(n) for n in sorted(z.namelist()) if n.endswith(".tiff")]


def with_audio(source, target):
    with zipfile.ZipFile(source) as z:
        raw = json.loads(z.read("project.json"))
    f = np.arange(48_000)/48_000
    mix = np.stack([8000*np.sin(2*np.pi*f*440),6000*np.sin(2*np.pi*f*660)],axis=-1).astype("<i2")
    wavebytes = io.BytesIO()
    with wave.open(wavebytes,"wb") as w:
        w.setparams((2,2,48000,0,"NONE","not compressed"))
        w.writeframes(mix.tobytes())
    raw["audio"] = {"fileName":"score.wav","displayName":"Local generated cue","duration":1}
    with zipfile.ZipFile(target,"w",compression=zipfile.ZIP_STORED) as z:
        z.writestr("project.json",json.dumps(raw))
        z.writestr("audio/score.wav",wavebytes.getvalue())


def movie(pack, variant, name, label, audio):
    source = OUT/(name+".animuse-pack")
    if audio: with_audio(pack,source)
    else: source.write_bytes(pack.read_bytes())
    args = {"version":1,"jobs":[{"source":source.name,"format":"mp4","first":0,"last":12,"audio":audio}]}
    manifest = OUT/(name+".json")
    manifest.write_text(json.dumps(args))
    folder = OUT/name
    row, = run(["--manifest",manifest],folder)
    mp4 = folder/row["output"]
    vid = subprocess.check_output(["ffmpeg","-v","error","-i",str(mp4),"-an","-pix_fmt","rgb24",
                                   "-f","rawvideo","-"])
    rgb = np.frombuffer(vid,dtype=np.uint8).reshape(13,H,W,3)
    target = np.array([response(label,variant,f) for f in range(13)])
    white = target[:,:,:,:3]+(255-target[:,:,:,3:])
    err = np.abs(rgb-white)
    rms = np.sqrt(np.mean(err**2))
    assert err.max() < 24 and rms < 3, (label,rms,err.max())
    if audio:
        decoded = subprocess.check_output(["ffmpeg","-v","error","-i",str(mp4),"-map","0:a",
                                           "-f","s16le","-acodec","pcm_s16le","-"])
        signal = np.frombuffer(decoded,dtype="<i2").reshape(-1,2).astype(float)
        assert 26000 <= len(signal) <= 26624, len(signal)
        amp = np.abs(np.fft.rfft(signal[:24000],axis=0))
        peaks = amp.argmax(axis=0)*2
        assert np.array_equal(peaks,[440,660]), peaks
    return err.size, err.max(), rms, rgb


pixels = movie_count = linear_wins = 0
max_alpha = max_color = max_movie = worst_rms = ideal_rms = 0.
spill = 255
for label in ("parallel","pinhole"):
    actual = {}
    archives = {}
    for variant,(first,last) in RANGES.items():
        pack = FIXTURES/f"{label}-{variant}.animuse-pack"
        before = hashlib.sha256(pack.read_bytes()).hexdigest()
        images,path = stills(pack,first,last,OUT/f"{label}-{variant}")
        actual[variant] = dict(zip(range(first,last+1),images))
        archives[variant] = path
        for frame,rgba in actual[variant].items():
            expected = response(label,variant,frame)
            check = pregamma(rgba)
            alpha_err = np.max(np.abs(check[:,:,3]-expected[:,:,3]))
            assert alpha_err <= 5.5, (label,variant,frame,"alpha",alpha_err)
            max_alpha = max(max_alpha,alpha_err)
            assert not np.any(rgba[rgba[:,:,3]==0]), (label,variant,"zero alpha contains color")
            if variant!="grain":
                err = np.max(np.abs(check[:,:,:3]-expected[:,:,:3]))
                assert err <= 6.0, (label,variant,frame,"color",err)
                max_color = max(max_color,err)
            if variant.startswith("scan-") and frame in (4,7):
                ideal = response(label,variant,frame,ideal_scan=True)
                rms = np.sqrt(np.mean((ideal-expected)**2))
                assert rms < 1.25, (variant,frame,"rolling mesh approximation",rms)
                ideal_rms = max(ideal_rms,rms)
            if variant in {"box","sine"} and frame==4:
                gamma = response(label,variant,frame,linear=False)
                # Compare where both color models have a distinguishable gap.
                depth = np.max(np.abs(gamma[:,:,:3]-expected[:,:,:3]),axis=-1)
                mask = depth>3
                assert mask.sum() > 40
                wins = np.max(np.abs(check[:,:,:3]-expected[:,:,:3]),axis=-1)[mask] < np.max(np.abs(check[:,:,:3]-gamma[:,:,:3]),axis=-1)[mask]
                assert wins.mean() >= .93, (label,variant,wins.mean())
                linear_wins += int(wins.sum())
            pixels += rgba.shape[0]*rgba.shape[1]
        assert hashlib.sha256(pack.read_bytes()).hexdigest() == before

    spill = min(spill,int(actual["agent-target"][0][64,1,3]-actual["no-exterior"][0][64,1,3]))
    assert spill >= 9
    assert np.max(np.abs(actual["agent-target"][7][:,:,3]-actual["no-markers"][7][:,:,3])) > 24
    assert np.max(np.abs(pregamma(actual["box"][4])-pregamma(actual["instant"][4]))) > 8
    assert np.max(np.abs(actual["scan-down"][4][:,:,3]-actual["scan-up"][4][:,:,3])) > 4
    assert all(np.array_equal(actual["instant"][f][:,:,3],actual["grain"][f][:,:,3]) for f in actual["grain"])
    assert not np.array_equal(actual["instant"][4],actual["grain"][4])
    main = FIXTURES/f"{label}-agent-target.animuse-pack"
    require_svg_refusal(main,OUT/f"{label}-no-svg")
    for scale in (.5,.75):
        trimmed,_ = stills(main,4,4,OUT/f"{label}-scaled-{scale}",scale)
        ref = response(label,"agent-target",4,scale)
        assert np.max(np.abs(pregamma(trimmed[0])-ref)) <= 6.0
        pixels += trimmed.shape[1]*trimmed.shape[2]
    count,peak,rms,baseline = movie(main,"agent-target",label+"-exposure",label,True)
    movie_count += count
    max_movie = max(max_movie,peak)
    worst_rms = max(worst_rms,rms)
    if AGENT:
        direct = []
        for route in ("chat","agent"):
            path = AGENT/f"{label}-{route}.animuse-pack"
            tested,archive = stills(path,0,12,OUT/f"{label}-{route}-output")
            assert np.array_equal(tested,np.array(list(actual["agent-target"].values())))
            assert zip_data(archive) == zip_data(archives["agent-target"])
            _,_,_,movie_proof = movie(path,"agent-target",label+"-"+route+"-video",label,True)
            assert np.array_equal(movie_proof,baseline)
            direct.append(archive)
        assert zip_data(direct[0]) == zip_data(direct[1])
# A full-width raster cannot fit the detached-source overscan. A reduced
# scale really renders (not only --dry-run), without sizing GPU/Cairo storage
# by the logical SVG canvas.
with zipfile.ZipFile(FIXTURES/"parallel-agent-target.animuse-pack") as z:
    wide = json.loads(z.read("project.json"))
wide.update(canvasWidth=16_384,canvasHeight=96)
wide_scene = OUT/"wide.animuse"
wide_scene.write_text(json.dumps(wide))
blocked = OUT/"wide-over-budget"
failure, = run(["--format","tiff","--frame","4",wide_scene],blocked,failure=True)
assert "384 MiB" in failure["error"] and not list(blocked.iterdir()), failure
fit, _ = stills(wide_scene,4,4,OUT/"wide-half",.5)
assert fit.shape == (1,48,8192,4)
print(f"PASS mono temporal matte: {pixels:,} decoded TIFF positions, peak alpha {max_alpha:.3f}/255, "
      f"premultiplied color {max_color:.3f}/255; {linear_wins:,} linear-light discriminants; "
      f"{movie_count:,} decoded H.264 channel samples, peak {max_movie:.3f}/255, RMS {worst_rms:.3f}/255; "
      f"stereo 48kHz cue frequency retained, conservative discrete rolling mesh RMS {ideal_rms:.3f}/255, off-canvas contribution >= {spill}/255. "
      f"Actual chat versus Agent deliverable comparison: {'passed' if AGENT else 'not requested'}. Reference raster, not Metal.")
