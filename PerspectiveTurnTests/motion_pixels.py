"""Reopen the actual HTML + stereo WAV, never interpolate a separate proxy."""
from array import array
import base64
from hashlib import sha256
from io import BytesIO
import json
import math
import os
from pathlib import Path
import re
import subprocess as sp
import sys
import wave
import zipfile
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render


def probe(folder):
    html = folder / "Motion-Probe.html"
    _, svg, data = render.extract(html)
    assert data["fps"] == 24 and data["n"] == 49
    for f, pixels in render.frames(html, svg, 240, 160, 1, range(25)):
        im = Image.frombytes("RGBA", (240, 160), pixels, "raw", "BGRA")
        y = 100 - round(40 * min(f,24-f) / 12)
        expected = (30,174,206,255) if f < 12 else (237,74,34,255)
        assert im.getpixel((120,y)) == expected, (f, im.getpixel((120,y)))
        assert (im.getpixel((62,y+7))[3] > 200) == (f < 12), (f,"one-sided accessory")
        if f == 12: assert im.getpixel((120,100))[3] == 0, "still posing the endpoints"
    print("PASS 25 moving probe poses, 40 px lift and exact one-sided handover at f12")


def unpack(folder, stem):
    path = folder / (stem + ".html")
    page, svg, data = render.extract(path)
    assert (data["w"],data["h"],data["fps"],data["n"]) == (640,360,24,121)
    wav = base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"',page).group(1),validate=True)
    with zipfile.ZipFile(folder / (stem + ".animuse-pack")) as z:
        assert z.testzip() is None
        p = json.loads(z.read("project.json"))
        assert z.read("audio/" + p["audio"]["fileName"]) == wav
        assert len([b for b in p["bones"] if "turn:motion" in b.get("tags",[])]) == 6
        assert len(p["audioArrangement"]["clips"]) == 4
    with wave.open(BytesIO(wav),"rb") as reader:
        assert (reader.getnframes(),reader.getnchannels(),reader.getframerate(),reader.getsampwidth()) == (240000,2,48000,2)
        samples = array("h",reader.readframes(240000))
    assert 2000 < max(map(abs,samples)) < 32767
    return path,svg,data,wav,samples


def courier(folder, stem):
    html,svg,data,wav,samples = unpack(folder,stem)
    digests = []
    contacts = blinks = profile = lights = 0
    for f, pixels in render.frames(html,svg,640,360,1,range(120)):
        assert len(digests) == f
        digests.append(sha256(pixels).hexdigest())
        im = Image.frombytes("RGBA",(640,360),pixels,"raw","BGRA")
        assert min(pixels[3::4]) == 255, f
        direction = 1 if f < 48 else -1 if f >= 72 else 0
        tick = f if f < 72 else f-72
        base = 216 if direction > 0 else 408
        x = base + direction * tick * 4
        eye = [(xx-x) for xx in range(x-42,x+42) for y in range(116,166)
               if im.getpixel((xx,y))[:3] == (69,246,213)]
        lamp = [xx-x for xx in range(x-45,x+45) for y in range(122,162)
                if im.getpixel((xx,y))[:3] == (255,97,172)]
        if direction:
            # X marks and stepping periods derived independently, no bone data.
            mark = base + direction * (48 * (tick // 12) + 24)
            color = (243,185,109) if (tick // 12) % 2 == 0 else (199,137,92)
            strip = [im.getpixel((mark+direction*i,298))[:3] for i in range(-6,15)]
            assert sum(c == color for c in strip) >= 16, (f,mark,strip)
            contacts += 1
            if 21 <= tick <= 23:
                assert not eye, (f,"missing nested blink")
                blinks += 1
            else:
                assert len(eye) >= 30 and min(u*direction for u in eye) > 3, (f,"frontal slide",eye[:8])
                profile += 1
            assert (len(lamp) > 4) == (19 <= tick <= 28), (f,"accessory",lamp)
            lights += bool(lamp)
        elif f == 60:
            assert min(eye) < -8 and max(eye) > 8, "missing authored front view"
    assert (contacts,blinks,profile,lights) == (96,6,90,20)
    assert len(set(digests)) >= 110, len(set(digests))
    result = {"frames":len(digests),"distinct":len(set(digests)),"planted":contacts,"openProfiles":profile,
              "blinkFrames":blinks,"oneSidedLamp":lights,"wavSHA256":sha256(wav).hexdigest(),
              "rawFrameSHA256":digests}
    evidence = folder / (stem + "-Evidence.json")
    evidence.write_text(json.dumps(result,indent=2)+"\n")
    if stem == "Harbor-Chat" and (folder/"Harbor-Turn-Evidence.json").exists():
        original = json.loads((folder/"Harbor-Turn-Evidence.json").read_text())
        assert result == original, "reviewed chat output drifted from the controller"
        print("PASS reviewed chat and manual controller agree on all frame pixels and the stereo master")
    print("PASS",stem,len(set(digests)),"unique; 96 footfalls, 90 open profile frames, 6 blink frames, 20 accessory frames")
    render.board(html,svg,data,folder/(stem+"-Frames.png"),1,[0,19,24,38,53,60,67,82,96])
    if os.environ.get("TURN_MOVIE") == "1":
        encode(folder,stem,html,svg,wav,samples)


def encode(folder,stem,html,svg,wav,samples):
    path = folder / (stem+".mp4")
    audio = folder / (stem+".wav")
    assert audio.read_bytes() == wav
    # Draw the SVG at delivery resolution, not an upscaled preview bitmap.
    cmd = ["ffmpeg","-nostdin","-loglevel","error","-y","-filter_threads","1","-f","rawvideo",
           "-pix_fmt","bgra","-s","1280x720","-framerate","24","-i","-","-i",str(audio),
           "-map","0:v","-map","1:a","-vf","scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
           "-c:v","libx264","-threads","1","-crf","15","-colorspace","bt709","-color_primaries","bt709",
           "-color_trc","bt709","-g","48","-c:a","aac","-b:a","192k","-movflags","+faststart",
           "-metadata","title=潮汐邮差 · 回望","-metadata","comment=Animuse SVG runtime, offline host reference",str(path)]
    with sp.Popen(cmd,stdin=sp.PIPE) as enc:
        seen = 0
        for f,raw in render.frames(html,svg,1280,720,1,range(120)):
            assert f == seen
            enc.stdin.write(raw)
            seen += 1
        enc.stdin.close()
        assert enc.wait() == 0 and seen == 120
    info = json.loads(sp.check_output(["ffprobe","-v","error","-show_streams","-of","json",str(path)]))
    video,sound = info["streams"]
    assert (video["codec_name"],video["width"],video["height"],video["nb_frames"]) == ("h264",1280,720,"120")
    assert sound["codec_name"] == "aac" and sound["channels"] == 2 and sound["sample_rate"] == "48000"
    assert all(abs(float(s["duration"])-5) < 0.01 for s in (video,sound))
    sp.run(["ffmpeg","-loglevel","error","-xerror","-threads","1","-i",str(path),"-f","null","-"],check=True)
    encoded = array("h",sp.check_output(["ffmpeg","-loglevel","error","-i",str(path),"-map","0:a","-f","s16le","-"]))
    assert len(encoded) >= len(samples)
    def rms(values):
        return (sum(v*v for v in values)/len(values))**0.5
    similarity = sum(a*b for a,b in zip(encoded,samples))/(len(samples)*rms(samples)*rms(encoded[:len(samples)]))
    assert similarity > 0.98
    assert all(rms(encoded[i:i+48000]) > 200 for i in range(0,480000,48000))
    print("PASS H.264 delivery 1280x720 / 24fps / 5s, decoded 48 kHz stereo AAC correlation %.6f" % similarity)


if __name__ == "__main__":
    root = Path(sys.argv[1])
    if os.environ.get("TURN_INPUT_REVIEWED"):
        courier(root,"Harbor-Chat")
    else:
        probe(root)
        courier(root,"Harbor-Turn")
