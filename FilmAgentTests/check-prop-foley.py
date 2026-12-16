"""Independent archive, decoded picture and AAC proof for the native Foley mix."""
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import wave
import zipfile
import numpy as np

root = Path(sys.argv[1])
movie = root / "Film.mp4"
cues = json.loads((root / "foley-witness.json").read_text())
with zipfile.ZipFile(root / "Film.animuse-pack") as z:
    assert z.testzip() is None
    p = json.loads(z.read("project.json"))
    source_entries = [n for n in z.namelist() if n.endswith(".wav") and "agent-foley-" in n]
    assert len(source_entries) == len(cues) == 2
    assert {hashlib.sha256(z.read(n)).digest() for n in source_entries} == {
        hashlib.sha256((root / cue["file"]).read_bytes()).digest() for cue in cues}
cuts = [round(m["time"] * 24) for m in p["markers"]]
star, = [layer for layer in p["layers"] if "film-prop:star" in layer.get("tags", [])]
for cue, shot in zip(cues, [1, 3]):
    # Independent derive the start of sound from the actual authored angular
    # ownership keys: the incoming heading ends before the next hard cut.
    timing = [round(k["time"] * 24) for k in star["anim"]["rotation"]["keys"]
              if cuts[shot] <= round(k["time"] * 24) < cuts[shot+1]]
    assert len(timing) == 2 and timing[-1] == cue["frame"], (timing, cue)

probe = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-show_streams", "-show_frames",
    "-show_entries", "stream:frame=media_type,best_effort_timestamp_time", "-of", "json", movie
]))
video, audio = probe["streams"]
assert (video["codec_name"], video["width"], video["height"], video["avg_frame_rate"]) == ("h264", 1920, 1080, "24/1")
assert (audio["codec_name"], audio["channels"], audio["sample_rate"]) == ("aac", 2, "48000")
timeline = [float(f["best_effort_timestamp_time"]) for f in probe["frames"] if f["media_type"] == "video"]
assert len(timeline) == 240 and max(abs(t - f/24) for f, t in enumerate(timeline)) < 1e-6

stock = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", movie]
hashes = subprocess.check_output(stock + ["-an", "-vf", "scale=320:180:flags=area", "-threads", "1",
                                           "-f", "framemd5", "-"]).decode().splitlines()
pixels = [line.rsplit(",", 1)[-1] for line in hashes if not line.startswith("#")]
assert len(pixels) == len(timeline) and len(set(pixels)) >= 218
filter_ = "select=" + "+".join(f"eq(n\\,{cue['frame']})" for cue in cues) + ",scale=960:540:flags=area"
raw = subprocess.check_output(stock + ["-an", "-vf", filter_, "-vsync", "0", "-threads", "1",
                                       "-f", "rawvideo", "-pix_fmt", "rgb24", "-"])
frames = np.frombuffer(raw, np.uint8).reshape(len(cues), 540, 960, 3)
gold = []
for f, cue in zip(frames, cues):
    x, y = round(cue["x"]/2), round(cue["y"]/2)
    patch = f[y-12:y+13, x-12:x+13].astype(np.int32)
    r, g, b = patch.transpose((2, 0, 1))
    fill = float(np.mean((r >= 240) & (g >= 200) & (g <= 246) & (b >= 94) & (b <= 179) &
                         (r >= g+7) & (r >= b+66)))
    assert fill >= 0.65, (cue, fill)
    gold.append(fill)

def pcm(name, channels, length):
    with wave.open(str(root / name), "rb") as w:
        assert (w.getframerate(), w.getsampwidth(), w.getnchannels(), w.getnframes()) == (48000, 2, channels, length)
        return np.frombuffer(w.readframes(length), dtype="<i2").astype(np.float64).reshape(-1, channels)

samples = 480_000
base, ready = pcm("OriginalMix.wav", 2, samples), pcm("Score.wav", 2, samples)
expected = np.zeros((samples, 2))
mask = np.zeros(samples, bool)
for cue in cues:
    begin = cue["frame"] * 2000
    sound = pcm(cue["file"], 1, 11_520)
    assert abs(sound[0, 0]) == abs(sound[-1, 0]) == 0
    cuePan = cue["pan"]
    expected[begin:begin+len(sound)] += sound * cue["gain"] * np.array([min(1,1-cuePan), min(1,1+cuePan)])
    mask[begin:begin+len(sound)] = True
assert np.array_equal(base[~mask], ready[~mask])
dry_error = float(np.max(np.abs(ready - base - expected)))
assert dry_error < 2, dry_error

aac = np.frombuffer(subprocess.check_output(stock + ["-vn", "-c:a", "pcm_s16le", "-f", "s16le", "-"]),
                    dtype="<i2").astype(np.float64).reshape(-1, 2)[:samples]
full_corr = [float(np.corrcoef(aac[:, i],ready[:, i])[0,1]) for i in range(2)]
assert min(full_corr) > .995, full_corr
metrics = []
for cue in cues:
    at = cue["frame"] * 2000
    span = slice(at, at+6000)
    wanted, heard = expected[span], aac[span] - base[span]
    corr = float(np.corrcoef(wanted.ravel(),heard.ravel())[0,1])
    lr = float(np.linalg.norm(heard[:,0]) / np.linalg.norm(heard[:,1]))
    assert corr > 0.97, (cue, corr)
    assert (lr < 0.92) if cue["pan"] > 0 else (lr > 1.08), (cue, lr)
    # Ear-like transient window: strongest early cross-correlation still occurs
    # at the struck frame even after lossy encode, not one video frame later.
    window = expected[at+32:at+1056].ravel()
    lag = max(range(-48,49), key=lambda i: np.dot(window,(aac-base)[at+32+i:at+1056+i].ravel()))
    assert abs(lag) <= 6, (cue, lag)
    metrics.append(dict(frame=cue["frame"], cueCorrelation=corr, decodedLeftRightRMS=lr, lagSamples=lag))

result = dict(frames=len(pixels), unique=len(set(pixels)), goldFill=gold, sampleFrames=samples,
              peakDryQuantizationError=dry_error, unchangedFrames=int((~mask).sum()),
              fullAAC=full_corr, contact=metrics)
(root / "decoded-foley.json").write_text(json.dumps(result,indent=2)+"\n")
print("Decoded prop Foley:",json.dumps(result))
