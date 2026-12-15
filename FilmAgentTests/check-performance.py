"""Independent checks for the local 16-second city film."""
import array
import json
from pathlib import Path
import subprocess
import sys
import zipfile

root = Path(sys.argv[1])
movie = str(root / "Film.mp4")
with zipfile.ZipFile(root / "Film.animuse-pack") as package:
    assert package.testzip() is None
    p = json.loads(package.read("project.json"))
cuts = [round(m["time"] * 24) for m in p["markers"]] + [384]
assert cuts == [0, 50, 86, 121, 156, 192, 227, 278, 313, 348, 384], cuts
layers = p["layers"]

def tagged(tag):
    return [layer for layer in layers if tag in layer.get("tags", [])]

def keys(animation, channel):
    return {round(v["time"] * 24): v["value"] for v in animation[channel]["keys"]}

assert len(tagged("film-eyes")) == len(tagged("film-brow")) == 2
assert len(tagged("film-expression")) == 6
rain = tagged("film-rain")
assert len(rain) == 2
assert sorted(round(keys(l["anim"], "y")[23]) for l in rain) == [736, 1104]
eye, = [e for e in tagged("film-eyes") if e["name"].startswith("小兔")]
aperture = keys(eye["anim"], "scaleY")
assert max(v for f, v in aperture.items() if 156 <= f < 192) > 1.2
assert min(v for f, v in aperture.items() if 192 <= f < 227) < 0.1
assert all(v <= 0.1 for f, v in aperture.items() if 281 <= f < 313)
assert max(v for f, v in aperture.items() if 316 <= f < 348) >= 0.4
pan = keys(p["camera"], "x")
zoom = keys(p["camera"], "zoom")
path = [v for f, v in sorted(pan.items()) if 227 <= f < 278]
assert all(a <= b for a, b in zip(path, path[1:])) and path[-1] - path[0] > 50
assert zoom[312] - zoom[278] > 0.2 and zoom[348] == zoom[383] == 1
streams = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
v, = [s for s in streams if s["codec_type"] == "video"]
a, = [s for s in streams if s["codec_type"] == "audio"]
assert (v["codec_name"], v["width"], v["height"], v["avg_frame_rate"]) == ("h264", 1920, 1080, "24/1")
assert (a["codec_name"], a["sample_rate"], a["channels"]) == ("aac", "48000", 2)
assert all(abs(float(s["duration"])-16) < 0.025 for s in (a, v))

def decode(*args):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", movie, *args, "-"])

raw = decode("-an", "-vf", "scale=320:180", "-pix_fmt", "gray", "-f", "rawvideo")
size = 320*180
assert len(raw) == 384*size
frames = [raw[i:i+size] for i in range(0, len(raw), size)]
assert all(max(f)-min(f) > 40 for f in frames)
audio = array.array("h", decode("-vn", "-ac", "1", "-f", "s16le"))
if sys.byteorder != "little":
    audio.byteswap()
assert abs(len(audio) - 16*48000) < 1024
for first, last in zip(cuts, cuts[1:]):
    assert len(set(frames[first:last])) > 15
    assert max(map(abs, audio[first*2000:last*2000])) > 80
print(f"PASS performance: {len(set(frames))}/384 distinct decoded samples, {len(layers)} layers, pan {path[-1]-path[0]:.1f}px, stereo 48 kHz")
