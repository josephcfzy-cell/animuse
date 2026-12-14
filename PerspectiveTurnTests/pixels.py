"""Use the real Animuse HTML player (Node) and SVG/Cairo frame renderer."""
import hashlib
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

out = Path(sys.argv[1])
probe = out / "Turn-Probe.html"
_, svg, data = render.extract(probe)
assert (data["fps"], data["n"], data["w"], data["h"]) == (24, 49, 240, 160)
xs = []
for f, pixels in render.frames(probe, svg, 240, 160, 1, range(48)):
    def rgba(x, y):
        k = 4 * (y * 240 + x)
        b, g, r, a = pixels[k:k + 4]
        return r, g, b, a
    expected = (30, 174, 206, 255) if f < 18 else (237, 74, 34, 255)
    assert rgba(120, 100) == expected, (f, rgba(120, 100))
    points = [x for x in range(240) if rgba(x, 35)[3] > 128]
    assert 10 <= len(points) <= 14 and max(points) - min(points) == len(points) - 1, f
    xs.append((min(points) + max(points) + 1)/2)
assert len(xs) == 48 and abs(xs[0] - 120) < 1 and abs(xs[-1] - 190) < 1
assert abs(xs[18] - 172.90) < 1 and len(set(xs[6:31])) >= 18
assert all(abs(a-b) < 8 for a,b in zip(xs,xs[1:]))
print("PASS 48 real HTML frames: one moving silhouette, exact opaque occlusion, midpoint x=%.1f vs linear x=155" % xs[18])

fox = out / "Moon-Courier.html"
_, svg, data = render.extract(fox)
assert (data["fps"], data["n"], data["w"], data["h"]) == (24, 73, 640, 480)
digests = []
for f, pixels in render.frames(fox, svg, 640, 480, 1, range(72)):
    assert min(pixels[3::4]) == 255, f
    digests.append(hashlib.sha256(pixels).hexdigest())
assert len(digests) == 72 and digests[0] == digests[71]
assert len(set(digests[6:31])) >= 24 and len(set(digests[42:67])) >= 24
assert len(set(digests[30:42])) == 1
print("PASS 72 real character frames: authored holds, two turn arcs, closed loop")
render.board(fox, svg, data, out / "Moon-Courier-Frames.png", 1, [0,12,16,18,20,30])
