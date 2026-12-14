"""Independently check exported MOV streams and both channels of every PCM sample."""
import json, subprocess, sys, wave
from fractions import Fraction
from pathlib import Path

root = Path(sys.argv[1])
def probe(movie):
    return json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", str(movie)
    ]))["streams"]

assert [s["codec_type"] for s in probe(root/"controller.mov")] == ["video"]
with wave.open(str(root/"printed.wav"), "rb") as src:
    assert (src.getframerate(), src.getsampwidth(), src.getnchannels()) == (48000, 2, 2)
    sound = src.readframes(src.getnframes())
ntsc = Fraction(30000, 1001)
def cut(rate, start, end):
    lower, upper = [round(k*48000 / rate) for k in (start, end)]
    return sound[4*lower:4*upper].ljust((upper-lower)*4, b"\0")

clips = {}
for label, rate, first, last in [("source",24,1,3),("pal",25,2,4),
                                 ("ntsc-a",ntsc,1,3),("ntsc-b",ntsc,4,6),
                                 ("padding",24,6,8)]:
    path = root / (label+".mov")
    video, audio = probe(path)
    assert video["codec_name"] == "mjpeg" and Fraction(video["avg_frame_rate"]) == rate
    assert int(video["nb_frames"]) == last-first+1
    assert audio["codec_name"] == "pcm_s16le" and audio["channels"] == 2 and int(audio["sample_rate"]) == 48000
    assert abs(float(audio["duration"]) - float(video["duration"])) <= 1.01/48000
    data = subprocess.check_output(["ffmpeg","-v","error","-nostdin","-i",str(path),"-map","0:a:0","-f","s16le","-"])
    assert data == cut(rate,first,last+1), (label,len(data),len(cut(rate,first,last+1)))
    clips[label] = data
assert clips["ntsc-a"] + clips["ntsc-b"] == cut(ntsc,1,7)
assert clips["padding"][-4000:] == bytes(4000)
print("PASS ffmpeg MOV soundtrack:", sum(len(v) for v in clips.values())//2,
      "exact PCM16 values, rate and duration, NTSC seam, silence tail and silent default.")
