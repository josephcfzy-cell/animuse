"""Read back the two speaking profiles, not marker names or a count of host assertions."""
import array
import bisect
import hashlib
import io
import json
import math
from pathlib import Path
import re
import subprocess
import sys
import wave
import xml.etree.ElementTree as ET
import zipfile

root = Path(sys.argv[1])
movie = root / "Film.mp4"
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    assert p["duration"] == 12 and p["fps"] == 24
    cuts = [round(m["time"]*24) for m in p["markers"]] + [288]
    assert len(cuts) == 9 and cuts[0] == 0
    clips = [clip for clip in p["audioArrangement"]["clips"] if "score" not in clip]
    assert len(clips) == 4
    expected = [[0]*288 for _ in range(2)]
    names = ("小狐狸", "小兔")
    for (actor, shot), clip in zip([(0,2), (1,3), (1,5), (0,6)], clips):
        assert clip["source"]["displayName"] == f"本机{names[actor]}台词 · 镜{shot+1}"
        first, last = cuts[shot:shot+2]
        assert round(clip["start"]*24) == first
        with wave.open(io.BytesIO(pack.read("mixer/"+clip["source"]["fileName"]))) as wav:
            assert (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) == (1,2,48000)
            pcm = array.array("h", wav.readframes(wav.getnframes()))
        if sys.byteorder != "little":
            pcm.byteswap()
        n = (last-first)*2000
        assert 0 < len(pcm) <= n
        pcm.extend([0]*(n-len(pcm)))
        rms = [math.sqrt(sum(v*v for v in pcm[k:k+2000])/2000) for k in range(0,n,2000)]
        smoothed = rms[:1]+[(rms[k-1]+2*rms[k]+rms[k+1])/4 for k in range(1,len(rms)-1)]+rms[-1:]
        peak = max(smoothed)
        assert peak > 3000
        expected[actor][first:last] = [bisect.bisect_right([.12,.34,.62],v/peak) for v in smoothed]
    assert pack.read("audio/"+p["audio"]["fileName"]) == (root/"Score.wav").read_bytes()

# Recover the first contour from the native point keys. Each Q's endpoint
# precedes its control handle in storage; the SVG command has the other order.
by_id = {l["id"]:l for l in p["layers"]}
mouths = []
for actor, name in enumerate(names):
    mouth, = [l for l in p["layers"] if l["name"] == name+" · 口型"]
    cels = [by_id[i] for i in mouth["childIDs"]]
    assert len(cels) == 4
    for cel in cels:
        keys = cel["pointAnimation"]["keys"]
        assert [round(k["time"]*24) for k in keys] == cuts[:-1] and all(k["hold"] for k in keys)
        assert len({tuple((q["x"],q["y"]) for q in k["positions"]) for k in keys}) == 3
    mouths.append(cels)

# Check every exposure and decode the H.264 picture at each speaking close-up.
# Mouth strokes are extracted at three interior positions on a quadratic edge,
# where the cream-coloured face would be bright if the stroke were missing.
fills = ("#7E3A32","#643032","#462333","#3A2133")
width, height = 1920, 1080
hashes, readings, open_frames = set(), [], 0
with subprocess.Popen(["ffmpeg","-v","error","-xerror","-threads","2","-i",str(movie),
                       "-an","-vsync","0","-pix_fmt","gray","-threads","1","-f","rawvideo","-"],
                      stdout=subprocess.PIPE) as proc:
    for f in range(288):
        raw = proc.stdout.read(width*height)
        assert len(raw) == width*height
        hashes.add(hashlib.sha256(raw).digest())
        j = bisect.bisect_right(cuts,f)-1
        svg = ET.parse(root/f"{f:04d}.svg").getroot()
        seen = set()
        for group in svg.findall(".//{*}g"):
            for path in group:
                if path.get("fill") not in fills:
                    continue
                numbers = [float(x) for x in re.findall(r"-?[0-9]+(?:[.][0-9]+)?",path.get("d"))]
                actor = int(numbers[0] < 0)
                level = expected[actor][f]
                assert actor not in seen and path.get("fill") == fills[level], (actor,f,level)
                seen.add(actor)
                points = mouths[actor][level]["pointAnimation"]["keys"][j]["positions"]
                assert numbers == [points[i][v] for i in [0,2,1,4,3] for v in ["x","y"]], (f,numbers)
                if level:
                    open_frames += 1
                if actor != {2:0,3:1,4:0,5:1,6:0}.get(j):
                    continue
                a,b,c,d,tx,ty = map(float,group.get("transform")[7:-1].split())
                assert a > 1.9
                # The upper teeth are intentionally bright inside the wide mouth.
                for s in ((.16,.5,.84) if level == 3 else (.30,.5,.70)):
                    u,v,w = (1-s)**2, 2*s*(1-s), s*s
                    x,y = (numbers[k]*u+numbers[k+2]*v+numbers[k+4]*w for k in (0,1))
                    col,row = round(a*x+c*y+tx), round(b*x+d*y+ty)
                    assert 3 <= col < width-3 and 3 <= row < height-3
                    darkest = min(min(raw[r*width+col-2:r*width+col+3]) for r in range(row-2,row+3))
                    readings.append(darkest)
        assert seen == {0,1}
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(hashes) >= 260 and open_frames >= 32
assert len(readings) == (cuts[7]-cuts[2])*3 and max(readings) < 172, max(readings)
print(f"PASS: 576 independent dry-WAV→SVG selections, {open_frames} open frames, "
      f"{len(readings)} decoded mouth probes (peak minimum luma {max(readings)}), "
      f"{len(hashes)}/288 distinct H.264 pictures; synthetic voice fixtures, not TTS.")
