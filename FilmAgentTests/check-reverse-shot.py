"""Read the editable pack and the decoded pixels of the rainy dialogue test."""
import array
import bisect
import hashlib
import io
import json
import math
from pathlib import Path
import re
import subprocess
import sys
import wave
import xml.etree.ElementTree as ET
import zipfile

root = Path(sys.argv[1])
mandarin = "--mandarin-timing" in sys.argv[2:]
# Checked against the source fixture clock directly, NOT estimated from WAV
# loudness. Each opening, closure or rounding carries four equally loud frames.
timing = ("__mmmmaaaa__uuuu","__uuuu__mmmmaaaa")
pose_for = {"_":0,"m":0,"a":3,"u":4}
labels = {0:"闭合",3:"大开口",4:"口型 · 圆唇"}
decode = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(root/"Film.mp4")]
width, height, fps, frames = 1920, 1080, 24, 192
names = ("林舟", "阿洛")
staging = (None, 0, 1, 0, None)


def from_pcm(data):
    a = array.array("h", data)
    if sys.byteorder != "little":
        a.byteswap()
    return a


def wave_pcm(data, channels):
    with wave.open(io.BytesIO(data)) as source:
        assert (source.getnchannels(), source.getsampwidth(), source.getframerate()) == (channels, 2, 48000)
        return from_pcm(source.readframes(source.getnframes()))


def similarity(a, b):
    return sum(x*y for x,y in zip(a,b)) / math.sqrt(sum(x*x for x in a)*sum(y*y for y in b))


pcm = from_pcm(subprocess.check_output(decode+["-vn","-ac","2","-ar","48000","-f","s16le","-"]))
with zipfile.ZipFile(root/"Film.animuse-pack") as package:
    assert not package.testzip()
    p = json.loads(package.read("project.json"))
    assert (p["name"],p["duration"],p["fps"],p["canvasWidth"],p["canvasHeight"]) == (
        "雨里的一把钥匙",8,fps,width,height)
    cuts = [round(marker["time"]*fps) for marker in p["markers"]] + [frames]
    assert len(cuts) == 6 and cuts[0] == 0 and all(b-a >= 12 for a,b in zip(cuts,cuts[1:]))
    master = wave_pcm(package.read("audio/"+p["audio"]["fileName"]),2)
    assert len(master) == 384000*2 and 0 <= len(pcm)-len(master) <= 2048
    mix_score = similarity(master,pcm[:len(master)])
    assert mix_score > .98
    clips = [c for c in p["audioArrangement"]["clips"] if "score" not in c]
    assert len(clips) == 3
    expected = [[0]*frames for _ in names]
    speech_scores = []
    for shot, clip in enumerate(clips,1):
        actor = staging[shot]
        first, end = cuts[shot:shot+2]
        assert clip["source"]["displayName"] == f"本机{names[actor]}台词 · 镜{shot+1}"
        assert round(clip["start"]*fps) == first
        dry = wave_pcm(package.read("mixer/"+clip["source"]["fileName"]),1)
        assert 12000 < len(dry) <= (end-first)*2000
        f = first*4000
        speech_scores.append(similarity(dry,[(pcm[i]+pcm[i+1])/2 for i in range(f,f+len(dry)*2,2)]))
        dry.extend([0]*((end-first)*2000-len(dry)))
        motion = [math.sqrt(sum(x*x for x in dry[k:k+2000])/2000) for k in range(0,len(dry),2000)]
        energy = motion[:1]+[(motion[k-1]+2*motion[k]+motion[k+1])/4 for k in range(1,len(motion)-1)]+motion[-1:]
        if mandarin:
            cue = timing[actor]
            for n,symbol in enumerate(cue):
                if symbol == "_":
                    assert motion[n] == 0
                else:
                    assert abs(motion[n]/32767-math.sqrt(.03125)) < .0001
                expected[actor][first+n] = pose_for[symbol]
            assert not any(motion[len(cue):])
        else:
            expected[actor][first:end] = [bisect.bisect_right([.12,.34,.62],value/max(energy)) for value in energy]
    assert min(speech_scores) > .75

layers = {l["id"]: l for l in p["layers"]}
eye_bounds, lips = [], []
for actor,name in enumerate(names):
    face, = [l for l in layers.values() if l["name"] == name+" · 面部"]
    head, eye, brow, mouth = [layers[i] for i in face["childIDs"]]
    assert "film-eyes" in eye["tags"] and mouth["kind"] == "switchLayer"
    eye_bounds.append(eye["bounds"])
    lips.append([layers[i]["art"]["shapes"][0]["fillHex"] for i in mouth["childIDs"]])


def xform(group):
    return list(map(float,group.find("./{*}g").get("transform")[7:-1].split()))


def pos(matrix, x, y):
    a,b,c,d,tx,ty = matrix
    return a*x+c*y+tx,b*x+d*y+ty


def luma(image, point, radius):
    x,y = map(round,point)
    assert radius <= x < width-radius and radius <= y < height-radius
    return min(min(image[j*width+x-radius:j*width+x+radius+1]) for j in range(y-radius,y+radius+1))


def ink(image, group, actor):
    # The source expression changes with each shot. Sample a fixed local
    # jaw region in the encoded movie, not the expected path or its bounds.
    a,b,c,d,tx,ty = xform(group)
    sign = 1-2*actor
    count = 0
    for v in range(-390,-344):
        for u in range(38,93):
            x,y = round(sign*u*a+v*c+tx),round(sign*u*b+v*d+ty)
            assert 0 <= x < width and 0 <= y < height
            count += int(image[x+width*y] < 100)
    return count


measurements = {shot:{s:[] for s in "mau_"} for shot in (1,2,3)}
hashes, eyeline, contrasts, lenses = set(), [], [], set()
with subprocess.Popen(decode+["-an","-vsync","0","-pix_fmt","gray","-threads","1","-f","rawvideo","-"],
                      stdout=subprocess.PIPE) as proc:
    for f in range(frames):
        image = proc.stdout.read(width*height)
        assert len(image) == width*height
        hashes.add(hashlib.sha256(image).digest())
        shot = bisect.bisect_right(cuts,f)-1
        speaker = staging[shot]
        svg = ET.parse(root/f"{f:04d}.svg")
        groups = {title.text:group for group in svg.findall("./{*}g")
                  if (title := group.find("./{*}title")) is not None}
        eye_xy = []
        for role,name in enumerate(names):
            m = xform(groups[name+" · 眼神"])
            b = eye_bounds[role]
            eye_xy.append(pos(m,(b["minX"]+b["maxX"])/2,(b["minY"]+b["maxY"])/2))
        seen = set()
        for group in groups.values():
            for path in group.findall("./{*}g/{*}path"):
                fill = path.get("fill")
                if fill not in lips[0]:
                    continue
                number = float(re.match(r"[ML](-?\d+(?:\.\d+)?)",path.get("d"))[1])
                actor = int(number < 0)
                assert actor not in seen and fill == lips[actor][expected[actor][f]], (f,actor,fill)
                seen.add(actor)
        assert seen == {0,1}
        if mandarin:
            for actor,name in enumerate(names):
                label = labels[expected[actor][f]]
                assert name+" · "+label in groups, (actor,f,label)
            if speaker is not None:
                offset = f-cuts[shot]
                if offset < len(timing[speaker]):
                    symbol = timing[speaker][offset]
                    group = groups[names[speaker]+" · "+labels[pose_for[symbol]]]
                    measurements[shot][symbol].append(ink(image,group,speaker))
        if speaker is None:
            assert eye_xy[0][0] < 700 < 1240 < eye_xy[1][0], (f,eye_xy)
        else:
            target = 646 if speaker == 0 else 1274
            x,y = eye_xy[speaker]
            assert abs(x-target) <= 54 and abs(y-398) <= 32, (f,eye_xy)
            assert eye_xy[1][0] >= 1920 if speaker == 0 else eye_xy[0][0] <= 0
            eyeline.append(abs(y-398))
            sign = 1-2*speaker
            # Pupil center in the actual decoded H.264, relative to its pale
            # sclera. A shared wide or missing/misattributed eye fails here.
            m = xform(groups[names[speaker]+" · 眼神"])
            dark = luma(image,pos(m,sign*65,-415),2)
            light = luma(image,pos(m,sign*44,-413),1)
            contrasts.append(light-dark)
            head = xform(groups[names[speaker]+" · 头"])
            lenses.add(round(math.hypot(head[0],head[1]),6))
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(hashes) == frames and len(contrasts) == cuts[-2]-cuts[1]
assert min(contrasts) > 60 and len(lenses) == 1 and min(lenses) >= 1.8, (min(contrasts),lenses)
if mandarin:
    for shot, sample in measurements.items():
        assert all(len(values)==4 for values in sample.values())
        assert min(sample["m"]) > 50
        assert max(sample["m"]+sample["_"])*1.35 < min(sample["u"]), (shot,sample)
        assert max(sample["u"])*1.75 < min(sample["a"]), (shot,sample)
    print("PASS: 48 decoded, independently labelled Mandarin timing frames including equal-volume /m/ /a/ /u/ "
          "and silent gaps. Synthetic tones, not recorded or synthesized Mandarin speech.")
print(f"PASS: {len(hashes)}/{frames} distinct decoded frames; {len(contrasts)} isolated eyes in three "
      f"matched close-ups, max eye-height error {max(eyeline):.3f}px; min decoded iris contrast {min(contrasts)}; "
      f"384 independently checked SVG mouth selections, AAC correlation {mix_score:.5f}, minimum dry correlation {min(speech_scores):.4f}.")
