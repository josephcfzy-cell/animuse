"""Independent readback of the drawn-actor fixture. Requires FFmpeg with libflite."""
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
movie = root / "Film.mp4"
harbor = "--harbor" in sys.argv[2:]
decode = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(movie)]
names = ("林舟", "阿洛")
fps = 24
frames = 288
width, height = 1920, 1080
actors = (None, 0, 1, 0, 1, None)
width_ratios = ((1, .86, 1, 1.15, 1, 1), (1, 1, .64, 1, 1.15, 1))
fills = ("#532436", "#502032", "#401A30", "#31152C")
expected = [[0] * frames for _ in names]


def samples(data):
    pcm = array.array("h", data)
    if sys.byteorder != "little":
        pcm.byteswap()
    return pcm


def wav(data, channels):
    with wave.open(io.BytesIO(data)) as w:
        assert (w.getnchannels(), w.getsampwidth(), w.getframerate()) == (channels, 2, 48000)
        return samples(w.readframes(w.getnframes()))


def similarity(a, b):
    assert len(a) == len(b)
    return sum(x*y for x, y in zip(a, b)) / math.sqrt(sum(x*x for x in a) * sum(y*y for y in b))


audio = samples(subprocess.check_output(decode + ["-vn", "-ac", "2", "-ar", "48000", "-f", "s16le", "-"]))
with zipfile.ZipFile(root / "Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    assert p["duration"] == 12 and p["fps"] == fps
    cuts = [round(m["time"]*fps) for m in p["markers"]] + [frames]
    assert cuts == [0, 32, 93, 147, 208, 255, 288]
    master = wav(pack.read("audio/" + p["audio"]["fileName"]), 2)
    assert len(master) == frames*4000 and 0 <= len(audio)-len(master) <= 2048
    mix_score = similarity(audio[:len(master)], master)
    assert mix_score > .98
    clips = [c for c in p["audioArrangement"]["clips"] if "score" not in c]
    assert len(clips) == 4
    speech_scores = []
    for shot, clip in enumerate(clips, 1):
        actor = actors[shot]
        first, end = cuts[shot:shot+2]
        assert clip["source"]["displayName"] == f"本机{names[actor]}台词 · 镜{shot+1}"
        assert round(clip["start"]*fps) == first
        dry = wav(pack.read("mixer/" + clip["source"]["fileName"]), 1)
        assert 12000 < len(dry) <= (end-first)*2000
        start = first*4000
        downmix = [(audio[i]+audio[i+1])/2 for i in range(start, start+2*len(dry), 2)]
        speech_scores.append(similarity(dry, downmix))
        dry.extend([0]*((end-first)*2000-len(dry)))
        energy = [math.sqrt(sum(v*v for v in dry[k:k+2000])/2000) for k in range(0, len(dry), 2000)]
        rms = energy[:1]+[(energy[k-1]+2*energy[k]+energy[k+1])/4 for k in range(1, len(energy)-1)]+energy[-1:]
        peak = max(rms)
        expected[actor][first:end] = [bisect.bisect_right([.12, .34, .62], v/peak) for v in rms]
    assert min(speech_scores) > .2 and all(set(row) == {0, 1, 2, 3} for row in expected)

layers = {l["id"]: l for l in p["layers"]}
plates = ("岬角与晚霞", "灯塔光束", "潮汐碎光", "鸥群", "归船", "栈桥与缆绳", "海草与近景灯")
scenery = [l for l in layers.values() if "cinema-harbor" in l["tags"]]
if harbor:
    assert sorted(l["name"] for l in scenery) == sorted(plates)
    assert all(l["art"]["shapes"] for l in scenery)
else:
    assert not scenery
banks = []
for actor, name in enumerate(names):
    face, = [l for l in layers.values() if l["name"] == name+" · 面部"]
    head, eye, brow, mouth = [layers[i] for i in face["childIDs"]]
    assert [len(l["art"]["shapes"]) for l in (head, eye, brow)] == [12, 4, 1]
    assert "film-eyes" in eye["tags"] and "film-brow" in brow["tags"]
    cels = [layers[i] for i in mouth["childIDs"]]
    assert [len(c["art"]["shapes"]) for c in cels] == [1, 1, 2, 3]
    banks.append(cels)
    for level, cel in enumerate(cels):
        assert cel["art"]["shapes"][0]["fillHex"] == fills[level]
        keys = cel["pointAnimation"]["keys"]
        assert [round(k["time"]*fps) for k in keys] == cuts[:-1] and all(k["hold"] for k in keys)
        spans = []
        for key in keys:
            xs = [q["x"] for q in key["positions"]]
            spans.append((max(xs)-min(xs)))
        assert all(abs(w/spans[0]-target) < 1e-6 for w, target in zip(spans, width_ratios[actor]))


def edge(points, u):
    # De Casteljau on the top contour, in order, not the point storage order.
    while len(points) > 1:
        points = [(x*(1-u)+s*u, y*(1-u)+t*u) for (x, y), (s, t) in zip(points, points[1:])]
    return points[0]


def luma(image, matrix, point):
    a, b, c, d, tx, ty = matrix
    x, y = point
    j, i = round(a*x+c*y+tx), round(b*x+d*y+ty)
    assert 3 <= i < height-3 and 3 <= j < width-3
    return min(min(image[k*width+j-2:k*width+j+3]) for k in range(i-2, i+3))


def contour(key, level):
    ix = [0, 2, 1, 4, 3] if level < 2 else [0, 3, 2, 1, 5, 4]
    return [(key["positions"][i]["x"], key["positions"][i]["y"]) for i in ix]


def check_harbor(svg, frame):
    observed = {}
    for group in svg.findall("./{*}g"):
        title = group.find("./{*}title")
        if title is not None and title.text in plates:
            assert title.text not in observed
            mat = list(map(float, group.find("./{*}g").get("transform")[7:-1].split()))
            observed[title.text] = mat, float(group.get("opacity"))
    assert set(observed) == set(plates)
    camera = observed[plates[0]][0]
    a, b, c, d, tx, ty = camera
    assert abs(a-d)+abs(b)+abs(c) < 1e-9 and a > 0
    t = frame/fps
    phase = (t+.51) % 5.6
    light = .055+.91*math.exp(-((phase-1.55)/.33)**2)+.78*math.exp(-((phase-2.35)/.28)**2)
    u = max(0, (t/12-.08)/.92)
    motion = ((0,0,light,.42),
              (9*math.sin(t*1.83),2*math.cos(t*2.3),.57+.27*math.sin(t*2.24),.42),
              (-59*t,10*math.sin(t*.83)-2*t,1,1),
              (978*(1-u)**1.64,2.3*math.sin(t*2.81)+1.6*math.cos(t*1.47),1,1))
    for name, (x, y, opacity, resolution) in zip(plates[1:5], motion):
        m, alpha = observed[name]
        ox = (m[4]-tx)/a-(1-1/resolution)*960
        oy = (m[5]-ty)/a-(1-1/resolution)*540
        assert abs(m[0]-a/resolution)+abs(ox-x)+abs(oy-y) < 1e-7, (name, frame, m, (x,y))
        assert abs(alpha-opacity) <= .000501, (name, frame, alpha, opacity)
    return observed["归船"][0]


hashes, lips, eyes, brows, counterexamples = set(), [], [], [], [0]*6
ferry_probes = []
with subprocess.Popen(decode + ["-an", "-vsync", "0", "-pix_fmt", "gray", "-threads", "1",
                                "-f", "rawvideo", "-"], stdout=subprocess.PIPE) as proc:
    for f in range(frames):
        image = proc.stdout.read(width*height)
        assert len(image) == width*height
        hashes.add(hashlib.sha256(image).digest())
        shot = bisect.bisect_right(cuts, f)-1
        svg = ET.parse(root / f"{f:04d}.svg")
        if harbor:
            ferry = check_harbor(svg, f)
            if shot == len(cuts)-2:
                # Warm glass sits above the dark hull. Sample both in the
                # actual decoder, not the vector source or canvas preview.
                lamp = luma(image, ferry, (1102,626))
                hull = luma(image, ferry, (1124,648))
                ferry_probes.append(lamp-hull)
        seen = set()
        for group in svg.findall(".//{*}g"):
            for path in group:
                fill = path.get("fill")
                if fill not in fills+("#15283B", "#372031"):
                    continue
                numbers = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?", path.get("d"))]
                actor = int(numbers[0] < 0)
                sign = 1-2*actor
                matrix = list(map(float, group.get("transform")[7:-1].split()))
                if fill not in fills:
                    if actors[shot] == actor:
                        if fill == "#15283B":
                            eyes.append(luma(image, matrix, (sign*65, -415)))
                        else:
                            brows.append(luma(image, matrix, (sign*55, -457)))
                    continue
                level = expected[actor][f]
                assert actor not in seen and fill == fills[level], (actor, f, level)
                seen.add(actor)
                keys = banks[actor][level]["pointAnimation"]["keys"]
                path_points = contour(keys[shot], level)
                actual = [v for pair in path_points for v in pair]
                assert len(numbers) == len(actual) and max(abs(x-y) for x, y in zip(numbers, actual)) <= .00051
                if actor != actors[shot]:
                    continue
                assert matrix[0] > 1.9
                count = 3 if level < 2 else 4
                original = contour(keys[0], level)
                for u in (.18, .82):
                    reading = luma(image, matrix, edge(path_points[:count], u))
                    lips.append(reading)
                    # Counterfactual: same viseme & head motion but neutral
                    # geometry. A still/default mouth would fail this control.
                    control = luma(image, matrix, edge(original[:count], u))
                    if control-reading > 60:
                        counterexamples[shot] += 1
        assert seen == {0, 1}
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(hashes) >= 270
assert len(lips) == 2*(cuts[-2]-cuts[1]) and len(eyes) == len(brows) == len(lips)//2
assert max(lips+eyes+brows) < 150, (max(lips), max(eyes), max(brows))
assert min(counterexamples[1:-1]) >= 10, counterexamples
if harbor:
    assert len(ferry_probes) == cuts[-1]-cuts[-2] and min(ferry_probes) > 65, ferry_probes
    print(f"PASS: 7 persistent vector plates, {4*frames} camera-inverted motions across "
          f"{len(cuts)-2} cuts; {len(ferry_probes)} decoded bow lamps, "
          f"minimum lamp/hull contrast {min(ferry_probes)}/255.")
print(f"PASS: {len(hashes)}/{frames} distinct decoded pictures; 576 dry-WAV→SVG matches, "
      f"{len(lips)} lip + {len(eyes)+len(brows)} eye/brow pixel probes, "
      f"{counterexamples[1:-1]} discriminated from neutral contours. "
      f"AAC/master similarity {mix_score:.5f}; minimum dry voice correlation {min(speech_scores):.4f}. "
      "Intercepted visual planner + Flite, not a live provider or iPhone render.")
