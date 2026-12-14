"""Decode the actual staged SVG with Animuse's trusted JS runtime. No mocked camera math."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402

root = Path(sys.argv[1])
width, height = 384, 216


def frames(name, indices):
    path = root / (name + ".html")
    _, svg, data = render.extract(path)
    assert (data["w"], data["h"]) == (width, height)
    result = dict(render.frames(path, svg, width, height, 1, indices))
    assert sorted(result) == sorted(indices)
    return result


def pixel(raw, x, y):
    start = (width * y + x) * 4
    b, g, r, a = raw[start:start + 4]
    return r, g, b, a


def contrast(raw, left):
    alpha = [pixel(raw, x, 106)[3] for x in range(left + 15, left + 85)]
    return max(alpha) - min(alpha)


def extent(raw, color):
    xs = [x for x in range(width) if color(*pixel(raw, x, 108))]
    return (xs[0] + xs[-1] + 1) / 2, len(xs)


def main():
    flat = frames("legacy", [0, 12, 24])
    off = frames("disabled", [0, 12, 24])
    assert flat == off, "Disabled depth changed a rendered pixel"
    assert pixel(flat[0], 192, 108) == (0, 85, 255, 255)
    on = frames("focus", [0, 12, 24, 47])
    sharp = frames("pinhole", [0, 24])
    for sample in [*on.values(), *sharp.values()]:
        assert pixel(sample, 192, 108)[0] > 220, "Z order reversed"
        assert all(0 <= c <= pixel(sample, 192, 108)[3] for c in pixel(sample, 192, 108)[:3])
    a = [(contrast(raw, 40), contrast(raw, 244)) for raw in on.values()]
    assert a[0][0] == 255 and a[0][1] < 24, a
    assert a[2][0] < 24 and a[2][1] == 255 and a[2] == a[3], a
    assert a[1][0] < a[1][1] and a[1][1] < 255, a
    assert all(contrast(raw, left) == 255 for left in [40, 244] for raw in sharp.values())
    # Two touching layers must be blurred as one premultiplied plane. Separate
    # blur passes leave a translucent crease at the join.
    assert min(pixel(on[0], x, 184)[3] for x in range(188, 196)) >= 245
    pan = frames("pan", [0, 24])
    foreground = [extent(raw, lambda r, g, b, a: r > 200 and b < 10) for raw in pan.values()]
    background = [extent(raw, lambda r, g, b, a: b > 200 and r < 10) for raw in pan.values()]
    assert foreground == [(128, 24), (104, 24)], foreground
    assert background == [(230, 12), (224, 12)], background
    stencil = frames("mask", [0, 24])
    window = [extent(raw, lambda r, g, b, a: a > 200) for raw in stencil.values()]
    assert window == [(192, 40), (168, 40)], window
    print("PASS decoded pixels: flat identical, z occlusion, near/far alpha contrast", a,
          "pan −24/−6 px, no blurred seam, projected stencil", window)


if __name__ == "__main__":
    main()
