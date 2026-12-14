"""Sample the production HTML runtime, not illustrations of the expected result."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402

root = Path(sys.argv[1])
W, H = 128, 96


def frames(name, samples=(0,)):
    page = root / (name + ".html")
    _, svg, data = render.extract(page)
    if name == "motion":
        layer = data["layers"][0]
        assert len(layer["pt"]) == 25 and "m" not in layer
    if name == "rig":
        assert "pt" in data["layers"][0] and "sp" not in data["layers"][0]
    return dict(render.frames(page, svg, W, H, 1, samples))


def pixel(raw, x, y=48):
    i = (y*W + x)*4
    b, g, r, a = raw[i:i+4]
    return r, g, b, a


def alpha(raw, x, y=48):
    return pixel(raw, x, y)[3]


def main():
    red, blue, clear = (255,0,0,255), (0,0,255,255), (0,0,0,0)
    for kind, colors in (("add", (red,red,red)), ("subtract", (red,clear,clear)),
                         ("intersect", (clear,red,clear)), ("clip", (red,blue,clear))):
        raw = frames(kind)[0]
        actual = tuple(pixel(raw,x) for x in (30,65,95))
        assert actual == colors, (kind, actual, colors)
    assert pixel(frames("separate")[0],64) == clear
    assert pixel(frames("bridge")[0],64) == red
    ring = frames("donut")[0]
    assert tuple(pixel(ring,x) for x in (8,32,64,96,115)) == (clear,red,clear,blue,clear)
    hollow = frames("outline")[0]
    assert tuple(pixel(hollow,x) for x in (10,30,50,80,114)) == (red,clear,clear,clear,red)
    sharp, soft = frames("add")[0], frames("round")[0]
    assert alpha(sharp,81,18) == 0 and alpha(soft,81,18) > 127
    motion = frames("motion", range(25))
    masks = frames("cutMask", range(25))
    assert len(set(motion.values())) == 25
    # Hidden animated cutter clips a separately translated target in world coordinates.
    for i in motion:
        assert motion[i][3::4] == masks[i][3::4], i
    for i, expected in [(0,40), (12,64), (24,88)]:
        gap = [x for x in range(9,119) if alpha(motion[i],x) < 128]
        assert len(gap) == 26 and (min(gap)+max(gap)+1)//2 == expected, (i,gap)
    matte = frames("matte", (0,24))
    assert [alpha(matte[i],x) for i in (0,24) for x in (16,100)] == [128,0,0,128]
    rig = frames("rig")[0]
    assert alpha(rig,52) == 0 and alpha(rig,33) == 255 and alpha(rig,66) == 255
    assert next(x for x in range(W) if alpha(rig,x)>127) == 20, "bone +8 and layer +4 applied once"
    print("PASS production HTML/SVG/JS pixels: four operators, soft bridge, hollow, curved hole, seam rounding, 25 animated cutter frames, 25 world masks, alpha and bone motion")


if __name__ == "__main__":
    main()


def art_channels():
    blue, green = (0,0,255,255), (0,255,0,255)
    samples = list(range(30)) + [0, 24, 12, 11]
    for i, raw in frames("HeldOrder", samples).items():
        assert pixel(raw,60) == (green if 12 <= i < 24 else blue), (i, pixel(raw,60))
        assert pixel(raw,90) == blue, (i,pixel(raw,90))
    pulse = frames("LiquidPulse", range(30))
    assert alpha(pulse[0], 64) == 0 and alpha(pulse[24], 64) == 255
    covered = [sum(raw[3::4]) for raw in pulse.values()]
    assert len(set(covered)) >= 20
    assert all(a <= b + 150 for a,b in zip(covered, covered[1:])), covered
    print("PASS HTML/SVG/JS pixels: forward and random-access held layer-local depth, clipped fill, animated SDF bridge and hold")


if __name__ == "__main__":
    art_channels()


def liquid_ink():
    red, blue, clear, green = (255,0,0,255), (0,0,255,255), (0,0,0,0), (0,255,0,255)
    for kind,inside in [("StrokeClip",blue), ("StrokeCut",clear)]:
        samples = frames(kind,(0,12,24))
        for f, expected in [(0,(red,red,red)),(12,(inside,red,red)),(24,(inside,red,inside))]:
            raw = samples[f]
            actual = tuple(pixel(raw,x) for x in [30,62,90])
            assert actual == expected, (kind,f,actual,expected)
            assert pixel(raw,8) == clear and pixel(raw,118) == clear
        assert pixel(samples[12],30,55) == red and pixel(samples[24],30,55) == inside
    base = frames("StrokeBase")[0]
    assert tuple(pixel(base,x) for x in [12,40,88]) == (clear,blue,clear)
    curve = frames("StrokeCurve")[0]
    assert any(pixel(curve,35,y) == blue for y in range(12,64))
    assert all(pixel(curve,90,y) == red for y in range(12,84))
    outline = frames("Silhouette",(0,12,24))
    for f,raw in outline.items():
        assert pixel(raw,55,10)==red and pixel(raw,60,50)==clear
        assert pixel(raw,45,48)==green and pixel(raw,76,48)==clear
    assert pixel(outline[0],112)==clear and pixel(outline[12],112)==green
    assert pixel(outline[0],10)==red and pixel(outline[24],10)==green
    print("PASS liquid pen HTML pixels: lead/hold/end, hidden arc, outside clip, cutout, source base, closed-edge masks and exposure")


if __name__ == "__main__":
    liquid_ink()
