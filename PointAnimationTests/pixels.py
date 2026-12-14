"""Sample production SVG/JS frames at the playhead, not screenshots of a mockup."""
from pathlib import Path
import hashlib
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402

root = Path(sys.argv[1])
width, height = 384, 216


def extract(name, indexes):
    page = root / (name + ".html")
    _, svg, data = render.extract(page)
    if name == "sail":
        layer = data["layers"][0]
        assert "m" not in layer, "Shape animation must not be layer translation"
        assert len(layer["pt"]) == 25 and len(layer["ptf"]) == 49
        assert all("C" in item[0] and "Q" in item[0] and "Z" in item[0] for item in layer["pt"])
        assert all(item[1] == layer["pt"][0][1] for item in layer["pt"])
    if name == "flat":
        assert not any("pt" in layer for layer in data["layers"])
    return dict(render.frames(page, svg, width, height, 1, indexes))


def alpha(raw, x, y):
    return raw[(width * y + x) * 4 + 3]


def tip(raw, x=192):
    return next(y for y in range(height) if alpha(raw, x, y) > 127)


def region(raw, x0, x1, y0, y1):
    return b"".join(raw[(width*y+x0)*4:(width*y+x1)*4] for y in range(y0, y1))


def main():
    flat = extract("flat", [0, 12, 24])
    assert len(set(flat.values())) == 1
    live = extract("sail", list(range(25)) + [47])
    assert len({hashlib.sha256(s).digest() for s in live.values()}) == 25
    assert live[24] == live[47], "Last key should hold"
    assert len({region(s, 43, 77, 27, 69) for s in live.values()}) == 1, "Reference dot moved"
    track = [tip(live[i]) for i in range(25)]
    assert all(x >= y for x, y in zip(track, track[1:]))
    assert [track[0], track[12], track[24]] == [132, 82, 32], track
    # The hidden moving path is used as a mask, not a static copy of its first pose.
    masks = extract("mask", [0, 12, 24])
    assert [tip(masks[i]) for i in (0, 12, 24)] == [132, 82, 32]
    skinned = extract("skinned", [0, 12, 24])
    for i, img in skinned.items():
        # +8 from the bone and +4 from the layer exactly once each.
        assert region(img, 12, 384, 0, 216) == region(live[i], 0, 372, 0, 216)
    print("PASS SVG raster: 25 unique curve frames, tip 132→82→32, stationary control dot, hold, hidden moving mask, rig +8 layer +4 once")


if __name__ == "__main__":
    main()
