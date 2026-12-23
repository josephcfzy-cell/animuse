#!/usr/bin/env python3
"""Exercise shipped Animuse HTML player + independent standalone SVG export."""
import json
from pathlib import Path
import sys
import zipfile
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples/Cinema"))
import render

root = Path(sys.argv[1])
ai = "--ai" in sys.argv[2:]
samples = [0, 6, 20, 31, 38, 44]
names = ["Source", "Pair", "Mirror", "Restored", "Linked"]
if ai:
    names.extend(["Chat", "Panel", "ChatCross", "PanelCross", "Native", "Flip"])
    for label in ["Chat", "Panel"]:
        receipt = json.loads((root / (label + ".receipt.json")).read_text())
        assert receipt["tools"] == ["layer_copy"] and receipt["layerDelta"] == 5
        assert receipt["boneDelta"] == 3 and receipt["assetDelta"] == 1 and not receipt["providerVerified"]
for label in names:
    with zipfile.ZipFile(root / (label + ".animuse-pack")) as z:
        assert z.testzip() is None
        data = json.loads(z.read("project.json"))
        assert len(data["layers"]) in [4,5,6,9]
        assert not data.get("linkedScenes")
        assert len(data["actions"]) == len(data["actionInstances"]) == len(data["smartBones"]) == len(data["rigSets"])

def player(label):
    file = root / (label + ".html")
    _, svg, meta = render.extract(file)
    assert meta["w"] == 640 and meta["h"] == 360 and meta["n"] == 49
    return dict(render.frames(file, svg, 640, 360, 1, list(range(48))))

def single(label, f):
    svg = (root / f"{label}-{f}.svg").read_text()
    if 'id="cam"' not in svg:
        i = svg.index(">",svg.index("<svg")) + 1
        svg = svg[:i] + '<g id="cam">' + svg[i:]
        svg = svg.replace("</svg>", "</g></svg>")
    render.setup(svg, 640, 360)
    return render.frame(json.dumps([f,{}]))[1]

def array(buf):
    return np.frombuffer(buf,np.uint8).reshape(360,640,4)

def swatches(image):
    return [np.nonzero(np.all(image[:,:,:3] == color,axis=2))[1] for color in [(0,0,255),(255,153,0),(62,177,255)]]

max_mean = 0
def check(label, f, expected, result):
    global max_mean
    a, b = array(expected), array(result)
    red, blue, amber = swatches(a)
    assert len(red) > 150 and len(blue) > 400, (label, f, "missing test image", len(red),len(blue))
    assert (len(amber) > 300) == (f < 36 or f >= 42), (label, f, "rig visibility",len(amber))
    if label in ["Pair","Native","Chat","Panel"]:
        target = np.maximum(a, a[:,::-1])
    elif label in ["Source","Restored"]:
        target = a
    else:
        target = a[:,::-1]
    delta = np.abs(target.astype(np.int16)-b)
    score = delta.sum() / max(1, np.count_nonzero(target[:,:,3]))
    max_mean = max(max_mean, score)
    assert score < 3.5, (label, f, "pixel deviation", score, delta.max())
    # Avoid a false positive where the image merely translates right: its
    # red/blue asymmetric stripe order must reverse, too.
    if label not in ["Source","Restored"]:
        r, bl, _ = swatches(b[:,320:])
        assert len(r) > 150 and len(bl) > 400 and r.mean() > bl.mean()+10, (label,f,"orientation")

def main():
    source = player("Source")
    assert len(set(source.values())) >= 44
    for label in names:
        frames = player(label) if label != "Source" else source
        assert set(frames) == set(range(48))
        for f in frames:
            check(label, f, source[f], frames[f])
        for f in samples:
            check(label, f, single("Source",f), single(label,f))
    print(f"PASS L03 OUTPUT: {len(names)*48} HTML player frames, {len(names)*6} SVG renders; mirrored RGB stripes, rig switch visibility and animated masks, worst signal-normalized channel sum {max_mean:.3f}.")


if __name__ == "__main__":
    main()
