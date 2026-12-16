"""Decode the imported portrait and real AAC mix from the delivered editable film."""
from pathlib import Path
import base64
import hashlib
import json
import math
import subprocess
import sys
import wave
import zipfile
import numpy as np

root = Path(sys.argv[1])
movie = root / "Film.mp4"
fixture = Path("FilmAgentTests/fixtures/reference-walk/profile.png").read_bytes()
cues = json.loads((root / "reference-footstep-witness.json").read_text())
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    cut = round(p["markers"][1]["time"]*24)
    assert p["fps"] == 24 and p["duration"] == 8
    skin, = [l for l in p["layers"] if l["kind"] == "image"]
    sheet, = [a for a in p["assets"] if a["id"] == skin["assetID"]]
    assert base64.b64decode(sheet["pngBase64"],validate=True) == fixture
    assert len(skin["weightOverrides"]) >= 45 and len(skin["boundBoneIDs"]) == 15
    sources = [n for n in pack.namelist() if "agent-foley-" in n]
    assert len(sources) == len(cues)
    assert {hashlib.sha256(pack.read(n)).digest() for n in sources} == {
        hashlib.sha256((root / cue["file"]).read_bytes()).digest() for cue in cues}
    authored = [c for c in p["audioArrangement"]["clips"] if "脚步" in c["source"]["displayName"]]
    assert [(round(c["start"]*24),c["pan"]) for c in authored] == [(e["frame"],e["pan"]) for e in cues]
assert any(cue["frame"] < cut for cue in cues) and any(cue["frame"] > cut for cue in cues)
for cue in cues:
    assert abs(cue["soleY"]-869) <= 1e-6 and cue["previousY"] < 869-1e-6
    assert math.dist((cue["soleX"],cue["soleY"]),(cue["nextX"],cue["nextY"])) <= 1e-6
    assert abs((cue["soleX"]-cue["camX"])*cue["z"]/960*.68-cue["pan"]) < 1e-10

probe = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-show_streams", "-show_frames",
    "-show_entries", "stream:frame=media_type,best_effort_timestamp_time", "-of", "json", movie]))
video,audio = probe["streams"]
assert (video["codec_name"],video["width"],video["height"],video["avg_frame_rate"]) == ("h264",1920,1080,"24/1")
assert (audio["codec_name"],audio["channels"],audio["sample_rate"]) == ("aac",2,"48000")
time = [float(f["best_effort_timestamp_time"]) for f in probe["frames"] if f["media_type"] == "video"]
assert len(time) == 192 and max(abs(t-i/24) for i,t in enumerate(time)) < 1e-6

decode = ["ffmpeg","-v","error","-xerror","-threads","2","-i",movie]
selected = sorted({f for cue in cues for f in (cue["frame"],cue["frame"]+1)})
rule = "select="+"+".join(f"eq(n\\,{f})" for f in selected)+",scale=960:540:flags=area"
raw = subprocess.check_output(decode+["-an","-vf",rule,"-vsync","0","-threads","1","-f","rawvideo","-pix_fmt","rgb24","-"])
pictures = dict(zip(selected,np.frombuffer(raw,np.uint8).reshape(len(selected),540,960,3)))

def pixels(frame,x,y,foot):
    x,y = round(x/2), round(y/2)
    extent = 25
    loX, hiX = max(0,x-extent), min(960,x+extent+1)
    loY, hiY = max(0,y-extent), min(540,y+extent+1)
    patch = pictures[frame][loY:hiY, loX:hiX].astype(np.int32)
    r,g,b = patch.transpose(2,0,1)
    if foot == 0:
        mask = (r>28)&(r<125)&(g>151)&(b>151)&(np.abs(g-b)<52)
    else:
        mask = (r>199)&(g>126)&(g<246)&(b<121)&((g-b)>43)
    yy,xx = np.nonzero(mask)
    assert len(xx) >= 42, (frame,foot,x,y,len(xx))
    return len(xx), (float((xx.mean()+loX+0.5)*2),float((yy.mean()+loY+0.5)*2))

counts,drifts = [],[]
for cue in cues:
    frame,foot = cue["frame"],cue["foot"]
    area,(x,y) = pixels(frame,cue["x"],cue["y"],foot)
    area_next,(xx,yy) = pixels(frame+1,cue["padNextX"],cue["padNextY"],foot)
    counts.extend([area,area_next])
    actual = ((x-960)/cue["z"]+cue["camX"],(y-540)/cue["z"]+cue["camY"])
    after = ((xx-960)/cue["nextZ"]+cue["nextCamX"],(yy-540)/cue["nextZ"]+cue["nextCamY"])
    drifts.append(math.dist(actual,after))
# Colored-texture centroid is independent of the exact calibrated point; a
# support pose can roll the outline slightly while the inner patch stays put.
assert max(drifts) <= 4.2, (drifts, [cue["frame"] for cue in cues])

hashes = subprocess.check_output(decode+["-an","-vf","scale=320:180:flags=area","-threads","1","-f","framemd5","-"]).decode().splitlines()
unique = len({line.rsplit(",",1)[-1] for line in hashes if not line.startswith("#")})
assert unique >= 188

def pcm(name,channels,count):
    with wave.open(str(root/name),"rb") as fp:
        assert (fp.getframerate(),fp.getsampwidth(),fp.getnchannels(),fp.getnframes()) == (48000,2,channels,count)
        return np.frombuffer(fp.readframes(count),"<i2").astype(np.float64).reshape(count,channels)

n = 384000
score,base = pcm("Score.wav",2,n),pcm("OriginalMix.wav",2,n)
component = np.zeros((n,2))
mask = np.zeros(n,bool)
for cue in cues:
    at = cue["frame"]*2000
    wav = pcm(cue["file"],1,7680)
    assert not wav[0,0] and not wav[-1,0]
    pan = cue["pan"]
    component[at:at+7680] += wav*cue["gain"]*np.array([min(1,1-pan),min(1,1+pan)])
    mask[at:at+7680] = True
error = float(np.max(np.abs(score-base-component)))
assert np.array_equal(score[~mask],base[~mask]) and error < 2.5
aac = np.frombuffer(subprocess.check_output(decode+["-vn","-c:a","pcm_s16le","-f","s16le","-"]),"<i2").astype(np.float64).reshape(-1,2)[:n]
whole = [float(np.corrcoef(score[:,i],aac[:,i])[0,1]) for i in range(2)]
assert min(whole) >= .995
heard = aac-base
corrs,lags = [],[]
for cue in cues:
    f = cue["frame"]*2000
    span = slice(f,f+3800)
    corr = float(np.corrcoef(component[span].ravel(),heard[span].ravel())[0,1])
    lag = max(range(-32,33),key=lambda t:np.dot(component[f+40:f+1300].ravel(),heard[f+40+t:f+1300+t].ravel()))
    assert corr >= .935 and abs(lag)<=10, (cue["frame"],corr,lag)
    corrs.append(corr)
    lags.append(lag)
result = dict(frames=len(time),unique=unique,steps=len(cues),cut=cut,minimumColorPixels=min(counts),
              maxDecodedTextureDrift=max(drifts),minimumAACCorrelation=min(corrs),
              maximumAACStartLag=max(abs(lag) for lag in lags),preservedSamples=int((~mask).sum()),
              archivePNG=hashlib.sha256(fixture).hexdigest()[:16],fullAACCorrelation=whole)
(root/"decoded-reference-footsteps.json").write_text(json.dumps(result,indent=2)+"\n")
print("Decoded reference footsteps:",json.dumps(result))
