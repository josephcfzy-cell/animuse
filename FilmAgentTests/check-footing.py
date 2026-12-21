"""Independent sample-specific check for the fox preview.

Evaluate world positions of a proxy at the bottom center of each leg's
bounds. The 8-second test film keys both walking passages on every frame.
This is not a pixel contact solver or a claim of perfect heel locking.
"""
import json
import math
from pathlib import Path
import sys
import zipfile

folder = Path(sys.argv[1])
with zipfile.ZipFile(folder / "Film.animuse-pack") as pack:
    assert pack.testzip() is None, "Invalid archive"
    project = json.loads(pack.read("project.json"))
    assert next(pack.read(f) for f in pack.namelist() if f.endswith(".wav")) == (folder / "Score.wav").read_bytes()

layers = {layer["name"]: layer for layer in project["layers"]}
assert len(project["markers"]) == 4 and project["fps"] == 24


def keyed(layer, field, frame):
    keys = layer["anim"][field]["keys"]
    return next(key["value"] for key in keys if abs(key["time"] * 24 - frame) < 0.0001)


def foot(leg, frame):
    layer = layers["小狐狸 · " + leg]
    body = layers["小狐狸"]
    box = layer["bounds"]
    pivot = layer["pivot"]
    theta = math.radians(keyed(layer, "rotation", frame))
    dx = (box["maxX"] + box["minX"]) / 2 - pivot["x"]
    dy = box["maxY"] - pivot["y"]
    sole_x = pivot["x"] + dx * math.cos(theta) - dy * math.sin(theta)
    sole_y = keyed(layer, "y", frame) + pivot["y"] + dx * math.sin(theta) + dy * math.cos(theta)
    x = keyed(body, "x", frame) + keyed(body, "scaleX", frame) * sole_x
    y = keyed(body, "y", frame) + keyed(body, "scaleY", frame) * sole_y
    return x, y


travel, gap, lift = [], [], []
cuts = [round(marker["time"] * 24) for marker in project["markers"]]
for shot in (0, 2):
    previous = None
    for frame in range(cuts[shot], cuts[shot + 1]):
        feet = [foot("近腿", frame), foot("远腿", frame)]
        support = int(feet[0][1] < feet[1][1])
        gap.append(abs(feet[support][1] - 869))
        lift.append(869 - min(p[1] for p in feet))
        if previous:
            # A frame where both touch belongs to both adjacent stances.
            for (x0, y0), (x1, y1) in zip(previous, feet):
                if abs(y0 - 869) < 1e-6 and abs(y1 - 869) < 1e-6:
                    travel.append(abs(x1 - x0))
        previous = feet

assert len(gap) == 112 and max(gap) < 1e-6 and len(travel) > 72 and max(travel) < 1e-6 and max(lift) > 12
print(f"Foot markers: {len(gap)} walking frames, max vertical error {max(gap):.3g}px, "
      f"max drift across {len(travel)} planted pairs {max(travel):.3g}px, max swing {max(lift):.2f}px")
