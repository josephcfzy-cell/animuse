"""Independently evaluate a mixed action + long-step take in the HTML player."""
from pathlib import Path
import json
import sys
import zipfile
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples/Cinema"))
import render


def inspect(folder, chat=False):
    stem = "Cadence24" if chat else "Cadence"
    file = folder / (stem + ".html")
    _, svg, meta = render.extract(file)
    assert (meta["fpsNumerator"], meta["fpsDenominator"]) == (24000, 1001)
    limit = 48 if chat else 96
    assert meta["n"] == limit+1
    archive = folder / ("Cadence24.animuse-pack" if chat else "Cadence-23.animuse-pack")
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
        project = json.loads(z.read("project.json"))
    assert project["actions"][0]["id"] == project["actionInstances"][0]["clipID"]
    assert project["actionInstances"][0]["repeats"] == limit//24
    cuts = [0, 6, 19, 30, 48] if chat else [0, 6, 21, 44, 67, 78, 96]
    for tr in (project["layers"][0]["anim"]["x"], project["camera"]["x"], project["bones"][0]["anim"]["rotation"]):
        assert [round(k["time"]*24000/1001) for k in tr["keys"]] == cuts
    error = 0
    poses = set()
    for f, frame in render.frames(file, svg, 300, 140, 1, list(range(limit))):
        image = np.frombuffer(frame, np.uint8).reshape(140, 300, 4)
        y, x = np.nonzero(np.all(image[:, :, :3] == (87, 182, 255), axis=2))
        assert len(x) > 120
        poses.add((round(float(x.mean())), round(float(y.mean()))))
        hold = max(t for t in cuts if t <= f) if 6 <= f < cuts[-2] else f
        if chat:
            run = np.interp(hold, [0,6,16,30,48], [37,45,100,175,205])
            target = 40+run-0.25*hold, 45-8+16*(f%24)/24
        else:
            target = 40+1.3*hold, 48-7+14*(f%24)/24
        delta = max(abs(x.mean()+0.5-target[0]), abs(y.mean()+0.5-target[1]))
        assert delta < 0.65, (f, target, x.mean()+0.5, y.mean()+0.5, delta)
        error = max(error, delta)
    assert len(poses) > limit//2
    print(f"PASS T10 {stem}: {limit} frames; camera/layer holds and live Y action, worst centroid error {error:.4f}px, archive CRC and curves matched.")


if __name__ == "__main__":
    inspect(Path(sys.argv[1]), "--chat" in sys.argv)
