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
decode = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(root / "Film.mp4")]
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    with wave.open(io.BytesIO(pack.read("audio/" + p["audio"]["fileName"]))) as f:
        assert (f.getnchannels(), f.getsampwidth(), f.getframerate(), f.getnframes()) == (2, 2, 48000, 384000)
        print_pcm = array.array("h", f.readframes(f.getnframes()))
assert p["duration"] == 8 and p["fps"] == 24
cuts = [round(m["time"] * 24) for m in p["markers"]]
assert cuts == [0, 39, 96, 153], cuts
by_name = {l["name"]: l for l in p["layers"]}
by_id = {l["id"]: l for l in p["layers"]}
body = by_name["小狐狸"]
head = by_name["小狐狸 · 头"]
feet = [by_name["小狐狸 · " + leg] for leg in ("近腿", "远腿")]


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
for c in cuts[1:3]:
    exact = []
    for i, foot in enumerate(feet):
        first, last = contact(c-1, foot), contact(c, foot)
        if max(abs(first[1]-869), abs(last[1]-869)) < 1e-6:
            exact.append(math.dist(first, last))
    assert exact and max(exact) < 1e-6, (c, exact)
    support_errors.extend(exact)
    a, b = world(body, (0, 0), c-1), world(body, (0, 0), c)
    advances.append(b[0]-a[0])
    assert advances[-1] > 3.8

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
moments = {f for c in cuts[1:3] for f in range(c-2, c+3)}
with subprocess.Popen(decode + ["-an", "-vf", "scale=480:270:flags=area", "-vsync", "0",
                                "-threads", "1", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
                      stdout=subprocess.PIPE) as proc:
    for frame in range(192):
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
        eye = camera_pt(world(head, (59, -388), frame), frame)
        nose = camera_pt(world(head, (141, -359), frame), frame)
        cheek = camera_pt(world(head, (104, -336), frame), frame)
        orange = camera_pt(world(head, (7, -413), frame), frame)
        assert 18 < nose[0]-eye[0] < 32, (frame, nose, eye)
        # Require real nose and iris ink, orange forehead and cream cheek
        # in four distinct neighborhoods predicted from the saved profile.
        ink = lambda r,g,b: r < 88 and g < 84 and b < 108
        land = [count(eye, 4, ink), count(nose, 4, ink),
                count(cheek, 4, lambda r,g,b: r > 166 and g > 122 and r > b+30),
                count(orange, 6, lambda r,g,b: r > 150 and 64 < g < r*.78 and b < g*.92)]
        assert min(land) >= 5, (frame, land, eye, nose, cheek, orange)
        observations.append((frame,round(nose[0]-eye[0],1),land))
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(seen) >= 187 and len(observations) == 10
print(f"PASS: 192 decoded frames ({len(seen)} distinct); {len(observations)} actual colored profile landmarks around F39/F96; "
      f"nose lead {min(x[1] for x in observations)}–{max(x[1] for x in observations)} px at 480×270; "
      f"fixed sole drift ≤{max(support_errors):.3g} world px; advances {[round(v,2) for v in advances]} px; AAC correlation {score_corr:.6f}")
