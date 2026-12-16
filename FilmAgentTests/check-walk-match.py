"""Independent editable-stage, decoded profile and AAC proof across real hard cuts."""
import array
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
duet = sys.argv[2:] == ["--duet"]
frames, seconds = (240,10) if duet else (192,8)
decode = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(root / "Film.mp4")]
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    with wave.open(io.BytesIO(pack.read("audio/" + p["audio"]["fileName"]))) as f:
        assert (f.getnchannels(), f.getsampwidth(), f.getframerate(), f.getnframes()) == (2, 2, 48000, seconds * 48_000)
        print_pcm = array.array("h", f.readframes(f.getnframes()))
assert p["duration"] == seconds and p["fps"] == 24
cuts = [round(m["time"] * 24) for m in p["markers"]]
assert cuts == ([0, 51, 102, 153, 204] if duet else [0, 39, 96, 153]), cuts
seams = cuts[3:4] if duet else cuts[1:3]
by_name = {l["name"]: l for l in p["layers"]}
by_id = {l["id"]: l for l in p["layers"]}
roles = ["小狐狸","小兔"] if duet else ["小狐狸"]
body = [by_name[role] for role in roles]
heads = [by_name[role+" · 头"] for role in roles]
feet = [[by_name[role+" · "+leg] for leg in ("近腿","远腿")] for role in roles]


def value(track, frame):
    # Exact on-frame keys for the continuous solver. This deliberately
    # does not evaluate another program's stance clock or cubic path.
    keys = track["keys"]
    if not keys:
        return track["defaultValue"]
    if frame <= round(keys[0]["time"] * 24):
        return keys[0]["value"]
    for a, b in zip(keys, keys[1:]):
        lo, hi = round(a["time"] * 24), round(b["time"] * 24)
        if frame == hi:
            return b["value"]
        if lo <= frame < hi:
            if a["easing"] == "segmentStep":
                return a["value"]
            assert a["easing"] == "linear", (a, b, frame)
            return a["value"] + (b["value"] - a["value"]) * ((frame - lo) / (hi - lo))
    return keys[-1]["value"]


def world(layer, point, frame):
    pivot = layer["pivot"]
    def axis(key):
        return value(layer["anim"][key], frame)
    x = (point[0] - pivot["x"]) * axis("scaleX")
    y = (point[1] - pivot["y"]) * axis("scaleY")
    angle = math.radians(axis("rotation"))
    c, s = math.cos(angle), math.sin(angle)
    pt = (pivot["x"] + axis("x") + c*x - s*y, pivot["y"] + axis("y") + s*x + c*y)
    parent = layer.get("parentID")
    return world(by_id[parent], pt, frame) if parent else pt


def contact(frame, foot):
    b = foot["bounds"]
    return world(foot, ((b["minX"] + b["maxX"]) / 2, b["maxY"]), frame)


def camera_pt(point, frame):
    cx, cy, z = (value(p["camera"][key], frame) for key in ("x", "y", "zoom"))
    return ((960 + (point[0]-cx)*z)/4, (540 + (point[1]-cy)*z)/4)


support_errors, advances = [], []
for i, feet_i in enumerate(feet):
    ground = 869+11*i
    for c in seams:
        exact = []
        for foot in feet_i:
            first, last = contact(c-1, foot), contact(c, foot)
            if max(abs(first[1]-ground), abs(last[1]-ground)) < 1e-6:
                exact.append(math.dist(first, last))
        assert exact and max(exact) < 1e-6, (i, c, exact)
        support_errors.extend(exact)
        a, b = world(body[i], (0, 0), c-1), world(body[i], (0, 0), c)
        advances.append(b[0]-a[0])
        assert advances[-1] > 3.8
different = 0
if duet:
    for f in range(cuts[2], cuts[4]):
        def swing(i):
            near, far = [contact(f, foot)[1] for foot in feet[i]]
            return 1 if near < 868+11*i else -1 if far < 868+11*i else 0
        different += int(swing(0) != swing(1))
        assert world(body[1], (0,0), f)[0]-world(body[0], (0,0), f)[0] > 670
    assert different > (cuts[4]-cuts[2])/2

decoded_pcm = array.array("h", subprocess.check_output(decode + ["-vn", "-ac", "2", "-ar", "48000", "-f", "s16le", "-"]))
if sys.byteorder != "little":
    print_pcm.byteswap()
    decoded_pcm.byteswap()
assert 0 <= len(decoded_pcm) - len(print_pcm) <= 2048
ref = print_pcm[::21]
other = decoded_pcm[:len(print_pcm):21]
score_corr = sum(a*b for a,b in zip(ref,other))/math.sqrt(sum(a*a for a in ref)*sum(b*b for b in other))
assert score_corr > .99, score_corr

width, height = 480, 270
observations = []
seen = set()
moments = {f for c in seams for f in range(c-2, c+3)}
with subprocess.Popen(decode + ["-an", "-vf", "scale=480:270:flags=area", "-vsync", "0",
                                "-threads", "1", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
                      stdout=subprocess.PIPE) as proc:
    for frame in range(frames):
        picture = proc.stdout.read(width * height * 3)
        assert len(picture) == width * height * 3
        seen.add(hashlib.sha256(picture).digest())
        if frame not in moments:
            continue
        def count(point, radius, predicate):
            x, y = (round(t) for t in point)
            return sum(predicate(*picture[n:n+3])
                       for j in range(y-radius, y+radius+1) for i in range(x-radius, x+radius+1)
                       if 0 <= i < width and 0 <= j < height for n in [3*(width*j+i)])
        for i,head in enumerate(heads):
            # Stock right cast is drawn mirrored. The root's authored
            # reflection must still turn that actual art in the intended direction.
            sense = -1 if i else 1
            def local(x, y):
                return camera_pt(world(head, (x*sense,y),frame),frame)
            eye, nose = local(59,-388), local(141,-359)
            cheek, forehead = local(104,-336), local(7,-413)
            assert 18 < nose[0]-eye[0] < 32, (frame,i,nose,eye)
            ink = lambda r,g,b: r < 88 and g < 84 and b < 108
            pale = lambda r,g,b: r > 166 and g > 122 and r > b+30
            fur = (lambda r,g,b: r > 180 and 145 < g <= r and b > 105) if i else (
                lambda r,g,b: r > 150 and 64 < g < r*.78 and b < g*.92)
            land = [count(eye,4,ink),count(nose,4,ink),count(cheek,4,pale),count(forehead,6,fur)]
            assert min(land) >= 5, (frame,i,land)
            observations.append((frame,round(nose[0]-eye[0],1),land))
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(seen) >= frames-5 and len(observations) == len(roles)*len(seams)*5
cadence = f"; {different}/{cuts[4]-cuts[2]} distinct stance frames" if duet else ""
print(f"PASS: {frames} decoded frames ({len(seen)} distinct); {len(observations)} colored profile observations around {seams}; "
      f"nose lead {min(x[1] for x in observations)}–{max(x[1] for x in observations)} px at 480×270; "
      f"fixed sole drift ≤{max(support_errors):.3g} world px; advances {[round(v,2) for v in advances]} px; AAC correlation {score_corr:.6f}{cadence}")
