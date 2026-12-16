"""Verify the reopened animated soles and independent production MP4, not the intended cadence."""
from pathlib import Path
import math
import hashlib
import json
import re
import subprocess
import sys
import wave
import zipfile
import numpy as np

root = Path(sys.argv[1])
movie = root / "Film.mp4"
events = json.loads((root / "footstep-witness.json").read_text())
steps = [e for e in events if "x" in e]
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    archived = [n for n in pack.namelist() if "agent-foley-" in n]
    assert len(archived) == len(events)
    assert {hashlib.sha256(pack.read(n)).digest() for n in archived} == {
        hashlib.sha256((root / e["file"]).read_bytes()).digest() for e in events}
cuts = [round(marker["time"] * 24) for marker in p["markers"]]
layers = {l["id"]: l for l in p["layers"]}
names = {l["name"]: l for l in p["layers"]}

def track(t, f):
    keys = t["keys"]
    if not keys:
        return t["defaultValue"]
    seconds = f/24
    for i,k in enumerate(keys):
        if k["time"] >= seconds:
            if not i or abs(k["time"]-seconds) < 1e-9:
                return k["value"]
            a = keys[i-1]
            kind = a["easing"]
            assert kind in ("linear", "step", "segmentStep", "easeInOut"), kind
            u = (seconds-a["time"])/(k["time"]-a["time"])
            if kind in ("step","segmentStep"):
                u = 0.0
            if kind == "easeInOut":
                u *= u*(3-2*u)
            return a["value"]+(k["value"]-a["value"])*u
    return keys[-1]["value"]

def world(layer, local, t):
    def value(key):
        return track(layer["anim"][key],t)
    pivot = (layer["pivot"]["x"],layer["pivot"]["y"])
    x,y = [(loc-p)*value("scale"+axis) for loc,p,axis in zip(local,pivot,"XY")]
    a = math.radians(value("rotation"))
    point = (pivot[0]+value("x")+x*math.cos(a)-y*math.sin(a),
             pivot[1]+value("y")+x*math.sin(a)+y*math.cos(a))
    parent = layer.get("parentID")
    return world(layers[parent],point,t) if parent else point

def view(point,f):
    x,y,z = (track(p["camera"][k],f) for k in ("x","y","zoom"))
    return ((point[0]-x)*z+960,(point[1]-y)*z+540)

pixel_targets = []
error = []
for event in steps:
    f = event["frame"]
    role, shoe = re.search(r"(小狐狸|小兔)(近|远)脚 · 脚步",event["label"]).groups()
    leg = names[role+" · "+shoe+"腿"]
    bounds = leg["bounds"]
    bx, by = (bounds["minX"]+bounds["maxX"])/2,bounds["maxY"]
    actual = world(leg,(bx,by),f)
    prior = world(leg,(bx,by),f-1)
    after = world(leg,(bx,by),f+1)
    floor = 869 if role == "小狐狸" else 880
    assert cuts[2] < f < cuts[4] and abs(actual[1]-floor) < 1e-6
    assert prior[1] < floor-1e-6 and math.dist(actual,after) < 1e-6
    x,y = view(actual,f)
    assert math.dist((x,y),(event["x"],event["y"])) < 1e-7
    error.append(math.dist(actual,after))
    # Look inside the shoe (not an exact edge hit). The dark ink outline
    # has both blue-biased RGB and a structurally contrasting sole edge.
    inside = world(leg,(bx,by-8),f)
    pixel_targets.append((f, role, shoe, view(inside,f), (x,y)))

probe = json.loads(subprocess.check_output([
    "ffprobe","-v","error","-show_streams","-show_frames",
    "-show_entries","stream:frame=media_type,best_effort_timestamp_time","-of","json",movie]))
v,a = probe["streams"]
assert (v["codec_name"],v["width"],v["height"],v["avg_frame_rate"]) == ("h264",1920,1080,"24/1")
assert (a["codec_name"],a["channels"],a["sample_rate"]) == ("aac",2,"48000")
timeline = [float(fr["best_effort_timestamp_time"]) for fr in probe["frames"] if fr["media_type"]=="video"]
assert len(timeline) == 288 and max(abs(f/24-t) for f,t in enumerate(timeline)) < 1e-6
decode = ["ffmpeg","-v","error","-xerror","-threads","2","-i",movie]
frames = sorted({f for f,*_ in pixel_targets})
rule = "select="+"+".join(f"eq(n\\,{f})" for f in frames)+",scale=960:540:flags=area"
raw = subprocess.check_output(decode+["-an","-vf",rule,"-vsync","0","-threads","1","-f","rawvideo","-pix_fmt","rgb24","-"])
pics = dict(zip(frames,np.frombuffer(raw,np.uint8).reshape(len(frames),540,960,3)))
outlines = []
for f,role,shoe,inside,sole in pixel_targets:
    ix,iy = [round(v/2) for v in inside]
    image = pics[f]
    patch = image[iy-4:iy+3,ix-4:ix+5].astype(np.int32)
    expected = np.array([20,40,60] if shoe=="近" else [19,43,61])
    match = int((np.linalg.norm(patch-expected,axis=2)<37).sum())
    outlines.append(match)
    assert match >= 10, (f,role,shoe,inside,match,patch[2,3].tolist())
hashes = subprocess.check_output(decode+["-an","-vf","scale=320:180:flags=area","-threads","1","-f","framemd5","-"]).decode().splitlines()
distinct = len({row.rsplit(",",1)[-1] for row in hashes if not row.startswith("#")})
assert distinct >= 280

def pcm(name, channels, frames):
    with wave.open(str(root/name),"rb") as w:
        assert (w.getframerate(),w.getsampwidth(),w.getnchannels(),w.getnframes()) == (48000,2,channels,frames)
        return np.frombuffer(w.readframes(frames),"<i2").astype(np.float64).reshape(frames,channels)

length = 576000
ready, base = pcm("Score.wav",2,length), pcm("OriginalMix.wav",2,length)
expected = np.zeros((length,2))
coverage = np.zeros(length,dtype=bool)
for cue in events:
    at = cue["frame"]*2000
    n = cue["samples"]
    sound = pcm(cue["file"],1,n)
    assert not sound[0,0] and not sound[-1,0]
    pan = cue["pan"]
    expected[at:at+n] += sound*cue["gain"]*np.array([min(1,1-pan),min(1,1+pan)])
    coverage[at:at+n] = True
assert np.array_equal(ready[~coverage],base[~coverage])
error_pcm = float(np.max(np.abs(ready-base-expected)))
assert error_pcm < 3.0, error_pcm
aac = np.frombuffer(subprocess.check_output(decode+["-vn","-c:a","pcm_s16le","-f","s16le","-"]),"<i2").astype(np.float64).reshape(-1,2)[:length]
overall = [float(np.corrcoef(aac[:,i],ready[:,i])[0,1]) for i in range(2)]
assert min(overall)>.995, overall
residue = aac-base
corrs, lags = [], []
for event in events:
    i = event["frame"]*2000
    # Overlapping Foley is part of the reference, but no dialogue or score is.
    span = slice(i,i+3800)
    corr = float(np.corrcoef(expected[span].ravel(),residue[span].ravel())[0,1])
    assert corr > .94, (event,corr)
    corrs.append(corr)
    win = expected[i+40:i+1300].ravel()
    lag = max(range(-36,37),key=lambda n:np.dot(win,residue[i+40+n:i+1300+n].ravel()))
    assert abs(lag) <= 10, (event,lag)
    lags.append(lag)
result = dict(frames=len(timeline),unique=distinct,steps=len(steps),prop=len(events)-len(steps),
              cut=cuts[3], minimumVisibleFootInkPixels=min(outlines), maxPlantDrift=max(error),
              maxPCMDifference=error_pcm, originalUnchangedSamples=int((~coverage).sum()),
              minimumAACFoleyCorrelation=min(corrs), maximumAACStartLagSamples=max(abs(v) for v in lags), fullAACCorrelation=overall)
(root/"decoded-footsteps.json").write_text(json.dumps(result,indent=2)+"\n")
print("Decoded footsteps:",json.dumps(result))
