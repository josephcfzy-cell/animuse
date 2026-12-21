"""Independent PCM/timing and decoded reaction-picture oracle for the J/L-cut fixtures."""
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
trailing = sys.argv[2:] == ["--trailing"]
packet = 2_000
fps, length = 24, 288
decode = ["ffmpeg","-v","error","-xerror","-threads","2","-i",str(root/"Film.mp4")]

def s16(blob):
    audio = array.array("h",blob)
    if sys.byteorder != "little":
        audio.byteswap()
    return audio

def wav(blob, channels):
    with wave.open(io.BytesIO(blob)) as source:
        assert (source.getnchannels(),source.getsampwidth(),source.getframerate()) == (channels,2,48000)
        return s16(source.readframes(source.getnframes()))

def corr(a,b):
    return sum(x*y for x,y in zip(a,b)) / math.sqrt(sum(x*x for x in a)*sum(y*y for y in b))

def rms(data):
    return math.sqrt(sum(x*x for x in data)/len(data))/32768

decoded = s16(subprocess.check_output(decode+["-vn","-ac","2","-ar","48000","-f","s16le","-"]))
with zipfile.ZipFile(root/"Film.animuse-pack") as z:
    assert not z.testzip()
    p = json.loads(z.read("project.json"))
    assert p["fps"] == fps and p["duration"] == length/fps
    cuts = [round(m["time"]*fps) for m in p["markers"]] + [length]
    assert cuts == ([0,44,99,144,199,243,288] if trailing else [0,44,88,144,188,243,288])
    mix = wav(z.read("audio/"+p["audio"]["fileName"]),2)
    assert len(mix) == 2*packet*length and 0 <= len(decoded)-len(mix) <= 2048
    assert corr(mix,decoded[:len(mix)]) > .99
    clips = [c for c in p["audioArrangement"]["clips"] if "score" not in c]
    assert len(clips) == 2
    evidence = []
    for clip, name, shot in zip(clips,["小狐狸","小兔"],[1,3] if trailing else [2,4]):
        assert clip["source"]["displayName"] == f"本机{name}台词 · 镜{shot+1}"
        start, cut = round(clip["start"]*fps), cuts[shot+int(trailing)]
        assert cut-start == (6 if trailing else 8)
        dry = wav(z.read("mixer/"+clip["source"]["fileName"]),1)
        if trailing:
            assert len(dry) == 14*packet and start+len(dry)//packet == cut+8
        for frame in (range(cut-1,cut+8) if trailing else (cut-1,cut)):
            n = (frame-start)*packet
            sample = dry[n:n+packet]
            j = frame*packet*2
            audible = [(decoded[t]+decoded[t+1])*0.5 for t in range(j,j+2*packet,2)]
            assert len(sample) == packet and rms(sample) > .10 and rms(audible) > .08
            score = corr(sample,audible)
            assert score > .90
            evidence.append((frame,round(rms(audible),3),round(score,4)))

# The fox's saturated coat fills the shot only when it appears, in contrast
# to the rabbit's parchment fur. Sample actual decoded picture around each
# edit (not stage poses or SVG metadata).
width,height = 480,270
samples = [cuts[2]-1,cuts[2],cuts[4]-1,cuts[4]]
colors = {}
seen = set()
with subprocess.Popen(decode+["-an","-vf","scale=480:270:flags=area","-vsync","0","-threads","1","-pix_fmt","rgb24","-f","rawvideo","-"],
                      stdout=subprocess.PIPE) as proc:
    for frame in range(length):
        picture = proc.stdout.read(width*height*3)
        assert len(picture) == width*height*3, frame
        seen.add(hashlib.sha256(picture).digest())
        if frame in samples:
            orange = 0
            for y in range(85,220):
                for x in range(40,439):
                    i = 3*(y*width+x)
                    r,g,b = picture[i:i+3]
                    orange += int(r > 178 and 64 < g < 150 and b < 104 and r > 1.59*g)
            colors[frame] = orange
    assert not proc.stdout.read(1) and proc.wait() == 0
if trailing:
    assert colors[98] - colors[99] >= 500 and colors[199] - colors[198] >= 500, colors
else:
    assert colors[88] - colors[87] >= 500 and colors[187] - colors[188] >= 500, colors
assert len(seen) >= 268, len(seen)
print(f"PASS: {len(seen)}/288 decoded frames; actual {'fox→rabbit and rabbit→fox' if trailing else 'rabbit→fox and fox→rabbit'} reactions {colors}. "
      f"48 kHz AAC vs dry take immediately before and after each cut (frame/RMS/correlation): {evidence}.")
