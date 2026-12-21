"""Verify this specific five-shot proof against the reopened project and decoded media."""
import array
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile

root = Path(sys.argv[1])
movie = root / "Film.mp4"
with zipfile.ZipFile(root / "Film.animuse-pack") as archive:
    assert archive.testzip() is None
    project = json.loads(archive.read("project.json"))

labels = ["8秒，小狐狸跑到海边", "小兔挥手", "小狐狸点头", "小兔纵身一跃", "两人一起鞠躬"]
markers = project["markers"]
assert [m["name"] for m in markers] == [f"{i+1} · {name}" for i, name in enumerate(labels)]
cuts = [round(m["time"] * 24) for m in markers] + [192]
assert cuts[0] == 0 and min(b-a for a,b in zip(cuts,cuts[1:])) >= 12
camera = project["camera"]
assert camera["exposure"]["angle"] == 180 and camera["exposure"]["samples"] == 4
actors = {layer["name"]:layer for layer in project["layers"]}


def values(channel, shot):
    return [k["value"] for k in channel["keys"] if cuts[shot] <= round(k["time"] * 24) < cuts[shot+1]]


assert max(map(abs,values(actors["小兔 · 近臂"]["anim"]["rotation"],1))) > 100
assert min(values(actors["小兔"]["anim"]["y"],3)) < 750
assert min(values(camera["zoom"],1)) >= 2 and max(values(camera["y"],1)) <= 480
assert max(values(camera["zoom"],4)) > 1 and values(camera["zoom"],4)[-1] == 1

streams = json.loads(subprocess.check_output(
    ["ffprobe","-v","error","-show_streams","-of","json",str(movie)]))["streams"]
video, = [s for s in streams if s["codec_type"] == "video"]
audio, = [s for s in streams if s["codec_type"] == "audio"]
assert (video["width"],video["height"],video["avg_frame_rate"]) == (1920,1080,"24/1")
assert audio["channels"] == 2 and int(audio["sample_rate"]) == 48000
assert all(abs(float(stream["duration"])-8) <= 1/24 for stream in (audio,video))


def decode(*args):
    return subprocess.check_output(["ffmpeg","-v","error","-threads","2","-i",str(movie),*args,"-"])


pixels = decode("-an","-vf","scale=320:180","-pix_fmt","gray","-f","rawvideo")
stride = 320*180
assert len(pixels) == 192 * stride
frames = [pixels[i:i+stride] for i in range(0,len(pixels),stride)]
assert min(max(f)-min(f) for f in frames) > 30, "blank or near-flat frame"
hashes = [hashlib.sha256(f).digest() for f in frames]
for i,(a,b) in enumerate(zip(cuts,cuts[1:])):
    assert len(set(hashes[a:b])) >= (b-a)*0.75, f"unexpected still in shot {i+1}"
samples = array.array("h",decode("-vn","-f","s16le"))
if sys.byteorder != "little":
    samples.byteswap()
assert abs(len(samples)//2 - 8*48000) < 2048
assert all(max(map(abs,samples[ch::2])) > 512 for ch in (0,1)), "silent audio channel"
print(f"PASS paragraph movie: shots {cuts}, {len(set(hashes))}/192 distinct luma frames, stereo 48 kHz")
