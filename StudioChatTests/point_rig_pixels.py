#!/usr/bin/env python3
"""Verify the *controller's* accepted, reopened Animuse document on trusted local
test outputs only. Uses production HTML, Node and librsvg; no substitute drawing."""
from hashlib import sha256
import json
from pathlib import Path
import sys
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render
from PIL import Image, ImageChops


def verify(root):
    receipt = json.loads((root / "PointRig.receipt.json").read_text())
    assert receipt["state"] == "committed_in_document"
    assert receipt["tools"] == ["flexi_set", "point_bind", "point_bind", "flexi_set", "point_bind"]
    assert receipt["fileWritten"] is False and receipt["providerVerified"] is False
    pack = root / "PointRig-author.animuse-pack"
    with ZipFile(pack) as archive:
        assert archive.testzip() is None
        project, = [json.loads(archive.read(f)) for f in archive.namelist() if f.endswith((".json", ".animuse"))]
    layer, = project["layers"]
    assert layer["art"]["shapes"][0]["pointRig"] == [-2, 1, -2, -1, -2]
    assert layer["flexibleBoneCount"] == 1
    assert layer["boundBoneIDs"] == [project["bones"][i]["id"] for i in [2, 1]]
    def frames(name):
        path = root / ("PointRig-" + name + ".html")
        _, svg, controls = render.extract(path)
        assert [controls[k] for k in ("w", "h", "fps", "n")] == [480, 270, 24, 25]  # One terminal interpolation sample.
        return dict(render.frames(path, svg, 480, 270, 1, range(24)))
    before, acted, reopened = [frames(k) for k in ("before", "accepted", "reopened")]
    assert len(before) == len(acted) == len(reopened) == 24
    assert len(set(before.values())) == 1
    assert len(set(reopened.values())) == 24 and acted == reopened
    assert [k for k in range(24) if before[k] != reopened[k]] == list(range(23))
    measured = []
    board = Image.new("RGB", (3*112, 2*102))
    matte = Image.new("RGB", (480, 270), (9, 36, 56))
    for f in range(24):
        def decode(frame):
            return Image.frombytes("RGBA", (480, 270), frame, "raw", "BGRA").convert("RGB")
        img = decode(reopened[f])
        left, top, right, bottom = ImageChops.difference(img, matte).getbbox()
        k = 1 - f/23
        assert left == 60 and bottom == 90
        assert abs(right - (110 + 30*k)) <= 1 and abs(top - (30 - 20*k)) <= 1, (f, top, right)
        assert img.getpixel((62, 86)) == (64, 172, 160)
        assert img.getpixel((59, 86)) == (9, 36, 56)
        assert img.getpixel((70, 91)) == (9, 36, 56)
        if f in [0,12,23]:
            for row, source in enumerate([decode(before[f]), img]):
                board.paste(source.crop((44,0,156,102)), ([0,12,23].index(f) * 112, row * 102))
        measured.append(dict(frame=f, left=left, top=top, right=right, bottom=bottom,
                             rgbBufferSHA256=sha256(img.tobytes()).hexdigest()))
    board.save(root / "PointRig-pixels.png")
    result = dict(entry="AppModel.sendChat -> review -> commit -> ProjectPack.load -> HTMExport",
                  packSHA256=sha256(pack.read_bytes()).hexdigest(), committedFrames=24, reloadPixelMatches=24,
                  changedAgainstSource=23, deviceTested=False, liveModelTested=False, frames=measured)
    (root / "PointRig-pixels.json").write_text(json.dumps(result, indent=2) + "\n")
    print("PASS W06 controller -> pack -> HTML runtime: 24/24 pixel-exact, 23/24 changed; "
          "measured right edge %d→%d px, left/bottom fixed at 60/90 px" %
          (measured[0]["right"], measured[-1]["right"]))


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
