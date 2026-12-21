#!/usr/bin/env python3
"""Read back the resumed role-cast film. All test "speech" is offline tones."""
import array
import io
import json
import math
import subprocess
import sys
import wave
import zipfile
from pathlib import Path

root = Path(sys.argv[1])
def decode(*args):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-threads", "2",
                                    "-i", str(root/"Film.mp4"), *args])

def pcm(data):
    result = array.array("h")
    result.frombytes(data)
    if sys.byteorder != "little":
        result.byteswap()
    return result

def waves(data, channels):
    with wave.open(io.BytesIO(data)) as file:
        assert (file.getframerate(), file.getsampwidth(), file.getnchannels()) == (48000, 2, channels)
        return pcm(file.readframes(file.getnframes()))

def hz(wave):
    first = next(i for i, x in enumerate(wave) if abs(x) > 400)
    window = wave[first:first+6000]
    rises = sum(a <= 0 < b for a, b in zip(window,window[1:]))
    assert len(window) == 6000
    return rises*48000/len(window)

video = decode("-an", "-vf", "scale=320:180", "-threads", "1", "-f", "framemd5", "-")
hashes = [line.split(b",")[-1] for line in video.splitlines() if not line.startswith(b"#")]
assert len(hashes) == 192 and len(set(hashes)) >= 181
decoded = pcm(decode("-vn","-ac","2","-ar","48000","-f","s16le","-"))
with zipfile.ZipFile(root/"Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    assert p["duration"] == 8 and p["fps"] == 24
    mix = waves(pack.read("audio/"+p["audio"]["fileName"]),2)
    assert len(mix) == 8*48000*2 and 0 <= len(decoded)-len(mix) <= 2048
    score = sum(x*y for x,y in zip(mix,decoded))/math.sqrt(sum(x*x for x in mix)*sum(y*y for y in decoded[:len(mix)]))
    assert score > 0.99
    clips = p["audioArrangement"]["clips"]
    assert len(clips) == 4 and len({c["source"]["fileName"] for c in clips}) == 4
    expected = [(12,330,"苏打","小兔台词"), (48,570,"Dean","小狐狸台词"),
                (96,330,"苏打","小兔台词"),(144,830,"白桦","旁白")]
    stems = []
    for clip,(start,pitch,voice,role) in zip(clips,expected):
        assert round(clip["start"]*24) == start
        assert clip["source"]["displayName"] == f"小米 MiMo · {voice} · {role}"
        data = pack.read("mixer/"+clip["source"]["fileName"])
        dry = waves(data,1)
        # Compare captured dry voice and the actual encoded mix, not clone names.
        offset = start*4000
        played = [(decoded[i]+decoded[i+1])/2 for i in range(offset,offset+len(dry)*2,2)]
        assert abs(hz(dry)-pitch) < 8.01 and abs(hz(played)-pitch) < 8.01
        stems.append(data)
    assert stems[0] == stems[2] and stems[1] != stems[0] and stems[3] != stems[1]
print(f"Resumed MiMo: {len(hashes)} decoded pictures, {len(set(hashes))} unique; 4 exact editable role tracks, reused WAV byte-identical, AAC/master r={score:.6f}")
