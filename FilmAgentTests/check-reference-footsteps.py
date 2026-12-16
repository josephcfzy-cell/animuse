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
from concurrent.futures import ThreadPoolExecutor
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
from PIL import Image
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

def color_mask(image,foot):
    r,g,b = image[:,:,:3].astype(np.int32).transpose(2,0,1)
    if foot == 0:
        mask = (r>28)&(r<125)&(g>151)&(b>151)&(np.abs(g-b)<52)
    else:
        mask = (r>199)&(g>126)&(g<246)&(b<121)&((g-b)>43)
    return mask if image.shape[2]==3 else mask & (image[:,:,3]>224)

def sample(image,x,y,foot,extents):
    x,y = round(x/2), round(y/2)+extents[2]
    loX, hiX = max(0,x-extents[0]), min(960,x+extents[0]+1)
    loY, hiY = max(0,y-extents[1]), min(540,y+extents[1]+1)
    mask = color_mask(image[loY:hiY,loX:hiX],foot)
    yy,xx = np.nonzero(mask)
    assert len(xx) >= 42, (foot,x,y,len(xx))
    center = (float((xx.mean()+loX+0.5)*2),float((yy.mean()+loY+0.5)*2))
    return len(xx),center,mask

def svg_skin(frame):
    doc = root / f"{frame:04d}.svg"
    tree = ElementTree.parse(doc)
    ns = "{http://www.w3.org/2000/svg}"
    layer, = [g.get("id") for g in tree.getroot() if g.tag == ns+"g" and
              any((child.text or "").endswith("本机试验素材") for child in g if child.tag == ns+"title")]
    with TemporaryDirectory(prefix="sole-",dir=root) as scratch:
        output = Path(scratch)/"layer.png"
        subprocess.run(["inkscape",str(doc),"--export-id="+layer,"--export-id-only","--export-area-page",
                        "--export-width=960","--export-filename="+str(output)],
                       check=True, capture_output=True, timeout=25)
        with Image.open(output) as raster:
            return np.asarray(raster.convert("RGBA"))

# Raster independently in Inkscape, isolating the deformed cutout from
# stage scenery. Compare the actually decoded H.264 shoe pixels to this
# changing reference, not to an assumption that the entire shoe is rigid.
with ThreadPoolExecutor(max_workers=2) as workers:
    expected_frames = dict(zip(selected,workers.map(svg_skin,selected)))

def iou(a,b):
    return float((a&b).sum()/(a|b).sum())

counts,drifts,whole_drifts,agreements,rejected = [],[],[],[],[]
band = (16,6,3)  # Lower strip around the calibrated support neighborhood.
for cue in cues:
    frame,foot = cue["frame"],cue["foot"]
    def observe(f,x,y,cx,cy,z):
        _,(fullX,fullY),_ = sample(pictures[f],x,y,foot,(25,25,0))
        area,(px,py),actual = sample(pictures[f],x,y,foot,band)
        _,_,ideal = sample(expected_frames[f],x,y,foot,band)
        wrong = np.zeros_like(ideal)
        wrong[6:,:] = ideal[:-6,:]
        agreements.append(iou(actual,ideal))
        rejected.append(iou(actual,wrong))
        counts.append(area)
        def stage(x,y): return ((x-960)/z+cx,(y-540)/z+cy)
        return stage(px,py),stage(fullX,fullY)
    a,wide = observe(frame,cue["x"],cue["y"],cue["camX"],cue["camY"],cue["z"])
    b,wide_next = observe(frame+1,cue["padNextX"],cue["padNextY"],cue["nextCamX"],cue["nextCamY"],cue["nextZ"])
    drifts.append(math.dist(a,b))
    whole_drifts.append(math.dist(wide,wide_next))
assert min(agreements) >= .78 and max(rejected) <= .48, (agreements,rejected)
assert max(drifts) <= 2.5, (drifts, [cue["frame"] for cue in cues])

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
              maxDecodedLowerShoeDrift=max(drifts),maxWholeShoeCentroidDrift=max(whole_drifts),
              minimumRasterOverlap=min(agreements),maximumShiftedRasterOverlap=max(rejected),minimumAACCorrelation=min(corrs),
              maximumAACStartLag=max(abs(lag) for lag in lags),preservedSamples=int((~mask).sum()),
              archivePNG=hashlib.sha256(fixture).hexdigest()[:16],fullAACCorrelation=whole)
(root/"decoded-reference-footsteps.json").write_text(json.dumps(result,indent=2)+"\n")
print("Decoded reference footsteps:",json.dumps(result))
