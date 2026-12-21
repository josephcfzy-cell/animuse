"""Check decoded samples and the editable project for the 14-second relay."""
import array
import json
from pathlib import Path
import subprocess
import sys
import zipfile

folder = Path(sys.argv[1])
movie = str(folder / "Film.mp4")
with zipfile.ZipFile(folder / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    project = json.loads(pack.read("project.json"))
cuts = [round(m["time"] * 24) for m in project["markers"]] + [336]
assert cuts == [0, 44, 76, 108, 152, 184, 209, 241, 272, 304, 336], cuts
flight, = [layer["anim"] for layer in project["layers"] if "film-transfer" in layer.get("tags", [])]
x, y = ([k["value"] for k in flight[axis]["keys"]] for axis in ("x", "y"))
assert len(x) == len(y) == cuts[-1] - cuts[4]
assert [round(k["time"] * 24) for k in flight["x"]["keys"]] == list(range(cuts[4], cuts[-1]))
release, catch = (round(k["time"] * 24) - cuts[4] for k in flight["rotation"]["keys"])
assert 0 < release < catch < cuts[5] - cuts[4]
rise = min(y[release], y[catch]) - min(y[release:catch+1])
assert x[catch] - x[release] > 150 and rise > 120
assert all(a <= b for a, b in zip(x[release:catch], x[release+1:catch+1]))
assert flight["opacity"]["keys"][-1]["value"] == 1
jump = y[cuts[5]-cuts[4]:cuts[6]-cuts[4]]
assert jump[0] - min(jump) > 80, "prop did not follow receiver"
streams = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
video, = [s for s in streams if s["codec_type"] == "video"]
audio, = [s for s in streams if s["codec_type"] == "audio"]
assert (video["codec_name"], video["width"], video["height"], video["avg_frame_rate"]) == ("h264", 1920, 1080, "24/1")
assert (audio["codec_name"], audio["channels"], audio["sample_rate"]) == ("aac", 2, "48000")
assert all(abs(float(s["duration"]) - 14) < 0.025 for s in (video, audio))

def decode(*args):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", movie, *args, "-"])

pixels = decode("-an", "-vf", "scale=320:180", "-pix_fmt", "gray", "-f", "rawvideo")
size = 320 * 180
assert len(pixels) == size * 336
frames = [pixels[i:i+size] for i in range(0, len(pixels), size)]
assert all(max(frame) - min(frame) > 40 for frame in frames)
assert len(set(frames)) >= 310
for cut in cuts[1:-1]:
    delta = sum(abs(a-b) for a, b in zip(frames[cut-1], frames[cut])) / size
    assert delta > 6, ("missing visual cut", cut, delta)
pcm = array.array("h", decode("-vn", "-ac", "1", "-f", "s16le"))
if sys.byteorder != "little":
    pcm.byteswap()
assert abs(len(pcm) - 14 * 48000) < 1024
for start, stop in zip(cuts, cuts[1:]):
    assert len(set(frames[start:stop])) >= 10, start
    assert max(map(abs, pcm[start*2000:stop*2000])) > 80, start
print(f"PASS relay: 10 shots, {len(set(frames))}/336 distinct decoded samples, 48 kHz audio in each shot, editable arc {rise:.1f}px")
