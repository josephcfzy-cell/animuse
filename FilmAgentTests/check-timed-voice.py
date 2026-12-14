#!/usr/bin/env python3
"""Independently decode the timed dialogue fixture; never use a real key."""
import array
import bisect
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
samples_per_frame = 2_000

def pcm(blob, channels):
    with wave.open(io.BytesIO(blob)) as stream:
        assert (stream.getframerate(), stream.getsampwidth(), stream.getnchannels()) == (48_000, 2, channels)
        data = array.array('h')
        data.frombytes(stream.readframes(stream.getnframes()))
        if sys.byteorder != 'little':
            data.byteswap()
        return data

def ffmpeg(*args):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-threads", "2", "-i", str(root/"Film.mp4"), *args])

def levels(dry, length):
    padded = list(dry) + [0] * (length*samples_per_frame-len(dry))
    rms = [math.sqrt(sum(x*x for x in padded[n:n+samples_per_frame]) / samples_per_frame)
           for n in range(0, len(padded), samples_per_frame)]
    smooth = rms[:1] + [(rms[n-1]+2*rms[n]+rms[n+1])/4 for n in range(1,len(rms)-1)] + rms[-1:]
    peak = max(smooth)
    return [bisect.bisect_right([0.12,0.34,0.62],v/peak) for v in smooth]

with zipfile.ZipFile(root/"Film.animuse-pack") as pack:
    assert pack.testzip() is None
    project = json.loads(pack.read("project.json"))
    clips = project["audioArrangement"]["clips"]
    assert len(clips) == 3 and project["duration"] == 6 and project["fps"] == 24
    expected = [0.0] * (2*48_000*6)
    timeline = [[0]*144 for _ in range(2)]
    for i,clip in enumerate(clips):
        f = round(clip["start"]*24)
        assert f == [13,54,96][i]
        n = [54,96,144][i] - f
        dry = pcm(pack.read("mixer/"+clip["source"]["fileName"]),1)
        assert len(dry) < 33_600 and max(abs(x) for x in dry) > 3_000
        if i < 2:
            timeline[i][f:f+n] = levels(dry,n)
        for k,sample in enumerate(dry):
            for channel,sign in enumerate((-1,1)):
                target = (f*samples_per_frame+k)*2+channel
                expected[target] += sample*min(1,1+sign*clip["pan"])
    wav = pack.read("audio/"+project["audio"]["fileName"])
    assert wav == (root/"Score.wav").read_bytes()
    master = pcm(wav,2)
    assert len(master) == len(expected)
    max_error = max(abs(a-b) for a,b in zip(expected,master))
    assert max_error <= 1.1, max_error

    for i,character in enumerate(("小狐狸","小兔")):
        actor = next(layer for layer in project["layers"] if layer["name"] == character+" · 口型")
        keys = actor["anim"]["switchIndex"]["keys"]
        frames = [round(key["time"]*24) for key in keys]
        actual = []
        for f in range(144):
            idx = bisect.bisect_right(frames,f)-1
            actual.append(int(keys[idx]["value"]) if idx >= 0 else 0)
        assert actual == timeline[i]
        print(character, "voiced frames:", sum(v > 0 for v in actual))

decoded = array.array('h')
decoded.frombytes(ffmpeg("-map", "0:a:0", "-f", "s16le", "-ac", "2", "-ar", "48000", "-"))
if sys.byteorder != 'little':
    decoded.byteswap()
assert len(master) <= len(decoded) <= len(master)+2048
correlation = []
for c in range(2):
    old, new = master[c::2], decoded[c:c+len(master):2]
    r = sum(x*y for x,y in zip(old,new))/math.sqrt(sum(x*x for x in old)*sum(y*y for y in new))
    correlation.append(r)
assert min(correlation) > 0.997, correlation
frames = ffmpeg("-an", "-vf", "scale=320:180", "-pixel_format", "rgb24", "-pix_fmt", "rgb24", "-f", "rawvideo", "-")
size = 320*180*3
assert len(frames) == 144 * size
distinct = len({hashlib.sha256(frames[k:k+size]).digest() for k in range(0,len(frames),size)})
assert distinct >= 139, distinct
print(f"PASS 288 mouth selections, {len(master):,} dry-to-master samples (max error {max_error:.2f} PCM units), "
      f"AAC master correlation {correlation[0]:.6f}/{correlation[1]:.6f}, {distinct}/144 distinct decoded video frames.")
