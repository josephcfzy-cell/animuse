"""Read the actual exported HTML runtime and rasterize every X-sheet fixture frame."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402


def main():
    page = Path(sys.argv[1]) / "SheetStudy.html"
    _, svg, data = render.extract(page)
    assert data["fps"] == 24 and data["n"] == 49
    pixels = list(render.frames(page, svg, 384, 216, 1, []))
    assert [f for f, _ in pixels] == list(range(48))
    for frame, raw in pixels:
        t = frame % 24
        position = min(t, 23 - t)
        for y, expected in [(56, (position // 2) * 2), (160, ((11 - position) // 3) * 3)]:
            row = raw[4*384*y:4*384*(y+1)]
            active = [x for x, a in enumerate(row[3::4]) if a > 127]
            assert len(active) == 32 and min(active)+16 == 27 + 30*expected, (frame, y, expected, active)
            offset = (27+30*expected)*4
            b, g, r, a = row[offset:offset+4]
            assert a == 255 and ((r > b) == (y == 56)), (frame, y, r, b, a)
    assert all(pixels[i][1] == pixels[i+24][1] for i in range(24))
    print("PASS X-sheet: 48 exported SVG raster frames / 96 independently predicted positions; shared loop matches byte-for-byte")


if __name__ == "__main__":
    main()
