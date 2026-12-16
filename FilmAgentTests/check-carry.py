"""Decode the actual carried-star regression movie. No pixel libraries needed."""
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile

folder = Path(sys.argv[1])
movie = str(folder / "Film.mp4")
with zipfile.ZipFile(folder / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    assert any(name.endswith(".wav") for name in pack.namelist())
    project = json.loads(pack.read("project.json"))

star, = [layer for layer in project["layers"] if "film-prop:star" in layer.get("tags", [])]
assert sum("prop" in layer.get("tags", []) for layer in project["layers"]) == 1
cuts = [round(marker["time"] * 24) for marker in project["markers"]]
assert len(cuts) == 6 and cuts[0] == 0
x, y = ({round(k["time"] * 24): k["value"] for k in star["anim"][axis]["keys"]}
        for axis in ("x", "y"))
assert len(x) == len(y) == 336
streams = json.loads(subprocess.check_output(
    ["ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
video, = [s for s in streams if s["codec_type"] == "video"]
audio, = [s for s in streams if s["codec_type"] == "audio"]
assert (video["codec_name"], video["width"], video["height"], video["avg_frame_rate"]) == ("h264", 1920, 1080, "24/1")
assert (audio["codec_name"], audio["channels"], audio["sample_rate"]) == ("aac", 2, "48000")
assert all(abs(float(s["duration"]) - 14) < 0.025 for s in (video, audio))

# Fixed 1× lens: the authored stage position is the screen position. Read a
# symmetric inner patch of the star, not the background or its SVG metadata.
width, height, half = 960, 540, 12
stride = width * 3
near_cut = set(cuts) | {f - 1 for f in cuts[1:]}
samples, hashes, seams = [], set(), {}
with subprocess.Popen(["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", movie,
                       "-an", "-vf", "scale=960:540:flags=area", "-vsync", "0", "-threads", "1",
                       "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE) as decoder:
    for frame in range(336):
        raw = decoder.stdout.read(stride * height)
        assert len(raw) == stride * height, frame
        hashes.add(hashlib.sha256(raw).digest())
        cx = int(round((x[frame] + star["pivot"]["x"]) / 2))
        cy = int(round((y[frame] + star["pivot"]["y"]) / 2))
        assert half <= cx < width-half and half <= cy < height-half
        patch = b"".join(raw[row * stride + (cx-half)*3:row * stride + (cx+half+1)*3]
                         for row in range(cy-half, cy+half+1))
        pixels = zip(patch[::3], patch[1::3], patch[2::3])
        gold = sum(r >= 240 and 200 <= g <= 246 and 94 <= b <= 179 and r >= g+7 and r >= b+66
                   for r, g, b in pixels) / ((2*half+1)**2)
        samples.append((frame, cx, cy, round(gold, 4)))
        if frame in near_cut:
            small = b"".join(raw[row*stride:row*stride+stride:18] for row in range(0, height, 6))
            seams[frame] = (small, patch, (cx, cy))
    assert not decoder.stdout.read(1) and decoder.wait() == 0

for cut in cuts[1:]:
    a, p0, center0 = seams[cut-1]
    b, p1, center1 = seams[cut]
    backdrop_change = sum(abs(i-j) for i, j in zip(a, b)) / len(a)
    patch_change = sum(abs(i-j) for i, j in zip(p0, p1)) / len(p0)
    assert center0 == center1 and patch_change < 16, (cut, center0, center1, patch_change)
    if cut in (cuts[2], cuts[4]):
        assert backdrop_change > 10, (cut, backdrop_change)
    print(f"Cut {cut}: steady star {center0}, patch RGB Δ {patch_change:.2f}, backdrop red Δ {backdrop_change:.2f}")

assert min(row[-1] for row in samples) >= .75 and len(hashes) >= 300, (min(row[-1] for row in samples), len(hashes))
with (folder / "decoded-carry.csv").open("w") as report:
    writer = csv.writer(report)
    writer.writerow(["frame", "halfres_x", "halfres_y", "gold_patch_fraction"])
    writer.writerows(samples)
print(f"Decoded carry: star confirmed on all 336 frames, {len(hashes)} distinct frames, five cut seams, stereo AAC 48 kHz.")
