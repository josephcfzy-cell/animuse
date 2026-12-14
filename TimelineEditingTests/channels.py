"""Run exported Animuse JS, then rasterize and compare the actual switch/FBF output."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render


def main():
    original = []
    for version in ("live", "one", "both", "source", "restored"):
        page = Path(sys.argv[1]) / (version + ".html")
        _, svg, data = render.extract(page)
        assert data["fps"] == 24 and data["n"] == 49
        frames = list(render.frames(page, svg, 192, 96, 1, []))
        assert [f for f, _ in frames] == list(range(48))
        for f, raw in frames:
            alt = f < 12 or (24 <= f < 36 and version != "source")
            green = version not in ("one", "both") and alt
            yellow = version != "both" and not alt
            for x, rgb in [(48, "00ff00" if green else "ff0000"), (144, "ffff00" if yellow else "0000ff")]:
                i = 4 * (48 * 192 + x)
                assert raw[i:i+3][::-1].hex() == rgb and raw[i+3] == 255, (version, f, x, raw[i:i+4], rgb)
        if version == "live":
            original = frames
        if version == "restored":
            assert original == frames
    print("PASS T11 pixels: 240 HTML/Node/librsvg frames, 480 independent RGB+alpha probes; all restored images match byte-for-byte.")


if __name__ == "__main__":
    main()

    page = Path(sys.argv[1]) / "blocks.html"
    _, svg, data = render.extract(page)
    frames = list(render.frames(page, svg, 192, 96, 1, []))
    assert len(frames) == 48
    for f, raw in frames:
        row = raw[4*192*48:4*192*49]
        positions = [x for x,a in enumerate(row[3::4]) if a > 127]
        if f < 6 or 11 <= f < 17:
            assert not positions, (f,positions)
        else:
            center = 30 + 4 * min(24,f-6)
            assert positions == list(range(center-10,center+10)), (f,positions)
    print("PASS T11 block pixels: 48 exact frames, group in-point and hidden interval, resumed motion at original phase.")
