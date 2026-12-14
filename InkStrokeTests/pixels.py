"""Independent pixels via Animuse's shipped HTML player, Node and Cairo/librsvg."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402

root = Path(sys.argv[1])
W, H = 128, 96


def frames(name, samples=(0,)):
    page = root / (name + ".html")
    _, svg, data = render.extract(page)
    if name == "rig":
        assert "pt" in data["layers"][0] and "sp" not in data["layers"][0]
    if name == "restored":
        assert "ink" not in data["layers"][0] and "pt" not in data["layers"][0]
    if name == "color":
        layer = data["layers"][0]
        assert layer["pt"][0] == layer["pt"][24]
        assert layer["ink"][0] != layer["ink"][24]
    return dict(render.frames(page, svg, W, H, 1, samples))


def pixel(raw, x, y=48):
    i = (y*W + x)*4
    b, g, r, a = raw[i:i+4]
    return r, g, b, a


def alpha(raw, x, y=48):
    return pixel(raw, x, y)[3]


def height(raw, x):
    return sum(alpha(raw,x,y) > 127 for y in range(H))


def main():
    full = frames("taper")[0]
    # Linear radius and sRGB interpolation by distance along each source edge.
    for x in (17,32,45,63,65,82,95,110):
        t = (x+0.5-14)/50
        if t <= 1:
            width = 2 + t * 28
            rgb = ((1-t)*255, t*255, 0)
        else:
            width = 30 - (t-1)*26
            rgb = (0, (2-t)*255, (t-1)*255)
        assert abs(width-height(full,x)) <= 1.6, (x,width,height(full,x))
        assert all(abs(a-b) < 13 for a,b in zip(rgb, pixel(full,x))), (x,rgb,pixel(full,x))
    assert min(alpha(full,x) for x in range(16,113)) > 225
    write = frames("write",range(25))
    masks = frames("mask",range(25))
    assert not any(write[0]) and write[24] == full
    assert len(set(write.values())) == 25
    for f in range(25):
        assert masks[f][3::4] == write[f][3::4], f
        if f:
            t = f/24
            radius = (1 + t*28) if t < 0.5 else (15-(t-0.5)*26)
            end = max(x for x in range(W) if alpha(write[f],x) > 127)
            assert abs(end + 1 - (14+100*t+radius)) < 1.5, (f, end, radius)
    trim = frames("trim")[0]
    # 200 px total. Visible section is x=35..110 on the first subpath and
    # x=10..60 on the second. The pen is 12 px wide with circular caps.
    assert [alpha(trim,x,y) for (x,y) in ((25,15),(35,15),(100,15),(24,65),(70,65),(60,40))] == [0,255,255,255,0,0]
    assert height(trim,40) == 24
    hidden, shown = frames("hiding")[0], frames("restored")[0]
    assert [alpha(hidden,x) for x in (18,60,110)] == [0,255,0]
    assert [alpha(shown,x) for x in (18,60,110)] == [255,255,255]
    assert pixel(hidden,60) == pixel(shown,60) == (0,204,0,255)
    assert pixel(hidden,60,16) == pixel(shown,60,16) == (255,0,0,255)
    changed = frames("color",(0,12,24))
    assert changed[0][3::4] == changed[24][3::4]
    assert pixel(changed[0],64)[0] > 245 and pixel(changed[24],64)[2] > 235
    assert abs(pixel(changed[12],64)[0] - pixel(changed[12],64)[2]) < 18
    pressure = frames("pressure",(0,12,24))
    assert [height(pressure[f],64) for f in pressure] == [8,16,24]
    brush = frames("brush",range(25))
    assert len(set(brush.values())) == 7
    for f in brush:
        assert brush[f] == brush[f - f%4]
    rig = frames("rig",(0,24))
    assert pixel(rig[0],70,48)[1] > 230 and pixel(rig[24],70,20)[1] > 230
    assert alpha(rig[24],70,48) == 0
    page = root / "Inkflight.html"
    _, svg, data = render.extract(page)
    assert data["n"] == 97 and data["fps"] == 24
    wing = dict(render.frames(page, svg, 800, 450, 1, [0, 26, 52, 80, 95]))
    assert len(set(wing.values())) == 5
    for raw in wing.values():
        # No dark feathers clipping the top of the shot even at peak rotation.
        assert min(raw[2:800*4*8:4]) > 120
    print("PASS production HTML/SVG/JS pixels: measured taper + colour, 25 reveals, 25 matched moving masks, 2-subpath trim, hidden edges + restored fill, animated pressure + hue-only stops, 6 Hz brush and pose + bone")


if __name__ == "__main__":
    main()
