"""Independent reference for the two public projects pinned in MOHO-EXCHANGE.
Standalone: python3 -B MohoExchangeTests/sparse_position_proof.py DIR
No compilation, no networking, no execution of embedded content. With work
supplied by verify.py, compare real Swift outputs to the reference as well.
"""
from bisect import bisect_right
from hashlib import sha256
import json
from math import isclose
from pathlib import Path
import sys
from zipfile import ZipFile

CASES = [
    ("hand puppet.moho", "97aa62b045c4e9f818b5d6e526a9ffae597a4eaaec296956d1624ab5e38ecadd",
     b"-0.835531", b"-0.785531", 12, 36, 168),
    ("virus.moho", "1316ba5c92f49854f009fc377c4ae1adf4b8e84f6cefe7d52248bf66e1263efd",
     b"-2.018142", b"-1.968142", 18, 30, 144),
]


def channel(raw, is_bone):
    layer = json.loads(raw)["layers"][0]
    if is_bone:
        bones = layer["skeleton"]["bones"]
        row, = (b for b in bones if b["name"] == "prawa reka")
        result = row["anim_pos"]
        assert result["interp"][-1]["im"] == 5 and result["when"][-1] == 48
        return result
    assert layer["name"] == "kości"
    return layer["transforms"]["translation"]


def sample(track, axis, frame, bone):
    # This oracle checks Animuse's *linear local representation* and the
    # unmodified native cycle record, not desktop playback after the cycle.
    times = track["when"]
    i = bisect_right(times, frame)-1
    j = min(i+1, len(times)-1)
    u = 0 if i == j else (frame-times[i])/(times[j]-times[i])
    values = [v[axis] for v in track["val"]]
    return ((1-u)*values[i]+u*values[j]-(values[0] if bone else 0)) * (360 if axis == "x" else -360)


def verify(root, work=None):
    for name, digest, old, new, left, right, count in CASES:
        source = root / name
        assert sha256(source.read_bytes()).hexdigest() == digest
        with ZipFile(source) as f:
            raw = f.read("Project.mohoproj")
        data = json.loads(raw)["project_data"]
        assert [data[k] for k in ("height", "fps", "start_frame", "end_frame")] == [720, 24, 1, count]
        assert raw.count(old) == 1 and raw.count(new) == 0
        expected = raw.replace(old, new)
        if work is not None:
            with ZipFile(work / ("SparseXY-"+name)) as f:
                assert f.namelist() == ["Project.mohoproj"]
                assert f.read("Project.mohoproj") == expected
        bone = name == "virus.moho"
        before, after = channel(raw, bone), channel(expected, bone)
        assert before["when"] == after["when"] and before["interp"] == after["interp"]
        assert before["when"][1] == 1
        for frame in range(1, count+1):
            u = max(0, min((frame-left)/(24-left), (right-frame)/(right-24)))
            assert sample(before,"y",frame,bone) == sample(after,"y",frame,bone)
            assert isclose(sample(after,"x",frame,bone) - sample(before,"x",frame,bone), 18*u, abs_tol=1e-8)
        assert expected.replace(new,old) == raw
        print("Swift output + reference" if work else "reference only", name, count, "frames;",
              len(raw)-len(old), "unchanged JSON bytes;", right-left-1, "changed X samples")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
