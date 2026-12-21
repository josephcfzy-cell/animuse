"""Independent geometry and decoded pixel check for the six-shot set return."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile

root = Path(sys.argv[1])
cuts = (0, 33, 66, 100, 125, 158, 192)
with zipfile.ZipFile(root/"Film.animuse-pack") as pack:
    assert pack.testzip() is None
    p = json.loads(pack.read("project.json"))
    assert p["duration"] == 8 and p["fps"] == 24
    assert tuple(round(m["time"]*24) for m in p["markers"]) == cuts[:-1]
    assert next(pack.read(n) for n in pack.namelist() if n.startswith("audio/")) == (root/"Score.wav").read_bytes()

fox = next(layer for layer in p["layers"] if layer["name"] == "小狐狸")
assert sum("film-prop:star" in layer.get("tags", []) for layer in p["layers"]) == 1


def key(track, frame):
    return next(k["value"] for k in track["keys"] if abs(k["time"]*24-frame) < 1e-7)


for f, pos, sign in ((65, 19, -1), (124, 34, 1), (125, 19, -1), (157, 12, -1), (158, 12, 1), (191, 22, 1)):
    assert abs(key(fox["anim"]["x"], f)+fox["pivot"]["x"]-pos*19.2) < 1e-7
    assert key(fox["anim"]["scaleX"], f)*sign > .9
for field in ("x", "y", "zoom"):
    assert key(p["camera"][field], 65) == key(p["camera"][field], 125)

# Decode actual delivery frames. Isolate the gold star under the fox's
# grip by its independently known color, well below the sky in both sets.
width, height = 480, 270
needed = (65, 124, 125, 157, 191)
frames = {}
hashes = set()

with subprocess.Popen(["ffmpeg","-v","error","-xerror","-threads","2",
                       "-i",str(root/"Film.mp4"),"-an","-vf","scale=480:270:flags=area",
                       "-vsync","0","-threads","1","-pix_fmt","rgb24","-f","rawvideo","-"],
                      stdout=subprocess.PIPE) as proc:
    for f in range(cuts[-1]):
        image = proc.stdout.read(width*height*3)
        assert len(image) == width*height*3, f
        hashes.add(hashlib.sha256(image).digest())
        if f in needed:
            frames[f] = image
    assert not proc.stdout.read(1) and proc.wait() == 0

def prop_x(frame):
    image = frames[frame]
    detected = []
    for y in range(189, 215):
        for x in range(20, 215):
            i = (y*width+x)*3
            r, g, b = image[i:i+3]
            if r >= 223 and g >= 195 and 70 <= b <= 150 and r-g >= 12:
                detected.append(x)
    assert len(detected) >= 80, (frame, len(detected))
    detected.sort()
    return detected[len(detected)//2]

measured = {f:prop_x(f) for f in needed}
assert abs(measured[65]-measured[125]) <= 3, measured
assert measured[124]-measured[125] >= 52, measured
assert measured[125]-measured[157] >= 22, measured
assert measured[191]-measured[157] >= 43, measured
assert len(hashes) >= 175, len(hashes)

tracks = json.loads(subprocess.check_output(
    ["ffprobe","-v","error","-show_entries","stream=codec_type,width,height,r_frame_rate,duration,channels,sample_rate",
     "-of","json",str(root/"Film.mp4")]))["streams"]
video, audio = tracks
assert (video["width"],video["height"],video["r_frame_rate"]) == (1920,1080,"24/1")
assert audio["channels"] == 2 and audio["sample_rate"] == "48000" and abs(float(audio["duration"])-8) < .001
print(f"PASS: six-shot MP4 carried star's position at five independently decoded frames: {measured}; "
      f"{len(hashes)}/192 distinct frames, reopened editable camera and stage, 48 kHz stereo.")
