"""Decode the delivered movie and verify real colored pixels of the untouched fixture."""
import array
import base64
import hashlib
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import wave
import zipfile

root = Path(sys.argv[1])
fixture = Path("FilmAgentTests/fixtures/reference-walk/profile.png").read_bytes()
decode = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(root / "Film.mp4")]
timeline = json.loads((root / "walk-witness.json").read_text())
observations = {int(v["frame"]): [w for w in timeline if w["frame"] == v["frame"]] for v in timeline}
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    assert p["fps"] == 24 and p["duration"] == 6
    cut = round(p["markers"][1]["time"] * 24)
    assert cut == 53 and set(observations) == set(range(cut-4,cut+5))
    skin = next(l for l in p["layers"] if l["kind"] == "image")
    asset = next(a for a in p["assets"] if a["id"] == skin["assetID"])
    assert base64.b64decode(asset["pngBase64"],validate=True) == fixture
    assert len(skin["weightOverrides"]) >= 45 and len(skin["boundBoneIDs"]) == len(p["bones"]) == 15
    with wave.open(io.BytesIO(pack.read("audio/" + p["audio"]["fileName"]))) as f:
        assert (f.getnchannels(), f.getsampwidth(), f.getframerate(), f.getnframes()) == (2, 2, 48000, 288000)
        score = array.array("h", f.readframes(f.getnframes()))

sound = array.array("h", subprocess.check_output(decode + ["-vn", "-ac", "2", "-ar", "48000", "-f", "s16le", "-"]))
if sys.byteorder != "little":
    score.byteswap()
    sound.byteswap()
assert 0 <= len(sound)-len(score) <= 2048
a, b = score[::23], sound[:len(score):23]
score_corr = sum(x*y for x,y in zip(a,b))/math.sqrt(sum(x*x for x in a)*sum(y*y for y in b))
assert score_corr > .99

width, height = 960, 540
cyan = lambda r,g,b: 28 < r < 125 and g > 151 and b > 151 and abs(g-b) < 52
gold = lambda r,g,b: r > 199 and 126 < g < 246 and b < 121 and g-b > 43
peach = lambda r,g,b: r > 157 and 117 < g < 216 and 82 < b < 174 and 22 < r-g < 96
dark = lambda r,g,b: r < 105 and g < 95 and b < 113
used, patches = {}, {}
seen = set()
with subprocess.Popen(decode + ["-an","-vf","scale=960:540:flags=area","-vsync","0","-threads","1",
                                "-pix_fmt","rgb24","-f","rawvideo","-"],stdout=subprocess.PIPE) as proc:
    for f in range(144):
        data = proc.stdout.read(width*height*3)
        assert len(data) == width*height*3
        seen.add(hashlib.sha256(data).digest())
        if f not in observations:
            continue
        for probe in observations[f]:
            z, cx, cy = probe["z"], probe["camX"], probe["camY"]
            def raster(x,y):
                return 480+(x-cx)*z/2, 270+(y-cy)*z/2
            def gather(position, extent, accept):
                x,y = map(round,position)
                return [(u,v) for v in range(y-extent,y+extent+1) for u in range(x-extent,x+extent+1)
                        if 0 <= u < width and 0 <= v < height for n in [3*(width*v+u)] if accept(*data[n:n+3])]
            foot = int(probe["foot"])
            patch = gather(raster(probe["x"],probe["y"]-8),27,(cyan,gold)[foot])
            assert len(patch) > 35, (f,foot,len(patch))
            center = tuple(sum(x)/len(x) for x in zip(*patch))
            world = (cx+2*(center[0]+0.5-480)/z, cy+2*(center[1]+0.5-270)/z)
            patches[f,foot] = world
            used[f,foot] = len(patch)
            if foot == 0:
                eye = raster(probe["eyeX"],probe["eyeY"])
                nose = raster(probe["noseX"]-5,probe["noseY"])
                assert 11 < nose[0]-eye[0] < 33, (f,eye,nose)
                assert len(gather(eye,5,dark)) >= 9, (f,eye)
                assert len(gather(nose,6,peach)) >= 10, (f,nose)
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(seen) >= 140 and len(used) == 18
before = {int(w["foot"]):w for w in observations[cut-1]}
after = {int(w["foot"]):w for w in observations[cut]}
paired = [i for i in (0,1) if abs(before[i]["soleY"]-869) < .005 and abs(after[i]["soleY"]-869) < .005]
assert paired, (before,after)
drift = max(math.dist(patches[cut-1,i],patches[cut,i]) for i in paired)
assert drift < 3.6, (paired,drift)
print(f"PASS: original PNG {hashlib.sha256(fixture).hexdigest()[:16]}, decoded {len(seen)}/144 distinct frames; "
      f"visible eye/nose and both colored feet for nine frames around F{cut}, published AAC correlation {score_corr:.6f}; "
      f"independent decoded planted shoe centroid drift {drift:.3f} world px, min shoe patch {min(used.values())} pixels.")
