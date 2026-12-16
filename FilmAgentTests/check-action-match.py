"""Read the actual cut from the editable pack and locate the bright carried star in the MP4."""
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys
import zipfile

root = Path(sys.argv[1])
with zipfile.ZipFile(root/"Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    assert p["duration"] == 8 and p["fps"] == 24
    cuts = [round(item["time"]*24) for item in p["markers"]]+[192]
    assert len(cuts) == 7
    assert next(pack.read(n) for n in pack.namelist() if n.startswith("audio/")) == (root/"Score.wav").read_bytes()

a, cut, b = cuts[1], cuts[2], cuts[3]-1
focal = (a,cut-1,cut,b)
assert [k["value"] for k in p["camera"]["zoom"]["keys"]] == [1]*len(p["camera"]["zoom"]["keys"])
arm = next(layer for layer in p["layers"] if layer["name"] == "小狐狸 · 近臂")
assert sum("film-prop:star" in layer.get("tags", []) for layer in p["layers"]) == 1
def angle(frame):
    return next(k["value"] for k in arm["anim"]["rotation"]["keys"] if abs(k["time"]*24-frame) < 1.e-7)
assert abs(angle(a)) < 1.e-7 and abs(angle(b)) < 1.e-7
assert angle(cut-1) < -75 and angle(cut) < -75

width, height = 480, 270
seen, frames = set(), {}
with subprocess.Popen(["ffmpeg","-v","error","-xerror","-threads","2","-i",str(root/"Film.mp4"),"-an",
                       "-vf","scale=480:270:flags=area","-vsync","0","-threads","1","-pix_fmt","rgb24","-f","rawvideo","-"],
                      stdout=subprocess.PIPE) as decoder:
    for f in range(192):
        image = decoder.stdout.read(width*height*3)
        assert len(image) == width*height*3, f
        seen.add(hashlib.sha256(image).digest())
        if f in focal:
            frames[f] = image
    assert not decoder.stdout.read(1) and decoder.wait() == 0

def golden_prop(frame):
    visible = set()
    image = frames[frame]
    for y in range(92,219):
        for x in range(85,237):
            k = 3*(y*width+x)
            r,g,b = image[k:k+3]
            if r >= 223 and g >= 195 and 73 <= b <= 151 and r-g >= 12:
                visible.add((x,y))
    groups = []
    while visible:
        start = visible.pop()
        group = [start]
        cursor = 0
        while cursor < len(group):
            x,y = group[cursor]
            cursor += 1
            for neighbor in ((x+1,y),(x-1,y),(x,y+1),(x,y-1)):
                if neighbor in visible:
                    visible.remove(neighbor)
                    group.append(neighbor)
        groups.append(group)
    # Gold glare/sparks are typically much smaller than the five-point prop.
    # Use the object area, not matching the expected output coordinates.
    candidates = [g for g in groups if 115 <= len(g) <= 295]
    assert len(candidates) == 1, (frame, sorted(len(g) for g in groups)[-12:])
    group = candidates[0]
    return tuple(sum(p[i] for p in group)/len(group) for i in (0,1))

found = {f:golden_prop(f) for f in focal}
assert math.dist(found[cut-1],found[cut]) < 8, found
assert found[a][1]-found[cut-1][1] > 20 and found[b][1]-found[cut][1] > 20, found
assert math.dist(found[a],found[b]) < 5 and len(seen) >= 175, (len(seen),found)

tracks = json.loads(subprocess.check_output(["ffprobe","-v","error","-show_entries",
    "stream=codec_type,width,height,r_frame_rate,duration,channels,sample_rate","-of","json",str(root/"Film.mp4")]))["streams"]
video, audio = tracks
assert (video["width"],video["height"],video["r_frame_rate"]) == (1920,1080,"24/1")
assert audio["channels"] == 2 and audio["sample_rate"] == "48000" and abs(float(audio["duration"])-8) < .001
print(f"PASS: {len(seen)}/192 decoded frames; held prop moves through the cut, "
      f"no rest-pose reset: { {f:tuple(round(x,2) for x in xy) for f,xy in found.items()} }; actual 48 kHz stereo.")
