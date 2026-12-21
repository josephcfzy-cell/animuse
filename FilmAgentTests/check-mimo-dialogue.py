#!/usr/bin/env python3
"""Independently decode the approved mocked Xiaomi paragraph-to-film fixture."""
import array
import bisect
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import wave
import zipfile

folder = Path(sys.argv[1])
movie = folder / "Film.mp4"
def decode(*args):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(movie), *args])

def samples(data):
    pcm = array.array("h")
    pcm.frombytes(data)
    if sys.byteorder != "little":
        pcm.byteswap()
    return pcm

def wav(data, channels):
    with wave.open(io.BytesIO(data)) as stream:
        assert (stream.getframerate(), stream.getnchannels(), stream.getsampwidth()) == (48_000, channels, 2)
        return samples(stream.readframes(stream.getnframes()))

def voice_hz(take):
    start = next(j for j, x in enumerate(take) if abs(x) > 400)
    window = take[start:start+6000]
    rises = sum(a <= 0 < b for a, b in zip(window, window[1:]))
    return rises * 48_000 / len(window)

decode_video = decode("-an", "-vf", "scale=320:180", "-threads", "1", "-f", "framemd5", "-").splitlines()
hashes = [row.split(b",")[-1].strip() for row in decode_video if not row.startswith(b"#")]
assert len(hashes) == len(set(hashes)) == 240
audio = samples(decode("-vn", "-ac", "2", "-ar", "48000", "-f", "s16le", "-"))
with zipfile.ZipFile(folder / "Film.animuse-pack") as archive:
    assert archive.testzip() is None
    project = json.loads(archive.read("project.json"))
    assert project["duration"] == 10 and project["fps"] == 24
    rows = [x for x in project["audioArrangement"]["clips"] if "score" not in x]
    assert len(rows) == 3 and len({x["source"]["fileName"] for x in rows}) == 3
    markers = [round(m["time"]*24) for m in project["markers"]] + [240]
    assert len(markers) == 6
    master = wav(archive.read("audio/"+project["audio"]["fileName"]),2)
    assert len(master) == 960_000 and 0 <= len(audio)-len(master) <= 2048
    master2 = sum(x*x for x in master)
    audio2 = sum(audio[i]*audio[i] for i in range(len(master)))
    correlation = sum(a*b for a,b in zip(audio,master)) / math.sqrt(master2 * audio2)
    assert correlation > 0.99
    visemes = [[0]*240 for _ in range(2)]
    stems = []
    for i,(take,voice,hz) in enumerate(zip(rows,["冰糖","茉莉","冰糖"],[370,730,370])):
        actor = i%2
        role = ["小兔","小狐狸"][actor]
        start,end = markers[i+1:i+3]
        assert take["source"]["displayName"] == f"小米 MiMo · {voice} · {role}台词 · 镜{i+2}"
        assert round(take["start"]*24) == start
        dry = wav(archive.read("mixer/"+take["source"]["fileName"]),1)
        stems.append(dry)
        assert len(dry) <= (end-start)*2000 and abs(voice_hz(dry)-hz) <= 8.01
        rms = []
        for f in range(end-start):
            rms.append(math.sqrt(sum(x*x for x in dry[f*2000:(f+1)*2000])/2000))
        smooth = rms[:1]+[(rms[j-1]+2*rms[j]+rms[j+1])/4 for j in range(1,len(rms)-1)]+rms[-1:]
        visemes[actor][start:end] = [bisect.bisect_right([.12,.34,.62],r/max(smooth)) for r in smooth]
    assert stems[0] == stems[2] and stems[0] != stems[1]
    for i,actor in enumerate(("小兔","小狐狸")):
        mouth, = [x for x in project["layers"] if x["name"] == actor+" · 口型"]
        assert len(mouth["childIDs"]) == 4
        keys = mouth["anim"]["switchIndex"]["keys"]
        positions = [round(key["time"]*24) for key in keys]
        choices = []
        for f in range(240):
            ix = bisect.bisect_right(positions,f)-1
            choices.append(round(keys[ix]["value"]) if ix >= 0 else 0)
        assert choices == visemes[i], actor
print(f"MiMo fixture: {len(hashes)} distinct movie frames; 3 WAV takes, 480 keyed mouth frames, AAC/master {correlation:.6f}, no live provider")
