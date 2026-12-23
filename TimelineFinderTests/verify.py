"""Read production runtime pixels, not screenshots of a simulated timeline."""
import json
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render


def main():
    root = Path(sys.argv[1])
    times = json.loads((root/"events.json").read_text())
    assert times == [0,12,36]
    reference = []
    for stem in ("initial","reopened"):
        page = root/(stem+".html")
        _,svg,data = render.extract(page)
        assert data["fps"] == 24
        frames = list(render.frames(page,svg,192,96,1,[]))
        assert [i for i,_ in frames] == list(range(48))
        colors = []
        for i,raw in frames:
            start = 4*(192*48+48)
            rgb = raw[start:start+3][::-1].hex()
            assert rgb == ("ff0000" if 12 <= i < 36 else "00ff00") and raw[start+3] == 255
            colors.append(rgb)
        assert [i for i,c in enumerate(colors) if i == 0 or c != colors[i-1]] == times
        if reference:
            assert reference == frames
        reference = frames
    print("PASS T02 OUTPUT: 96 HTML/Node/librsvg frames; color transitions at 0/12/36 coincide with searched exposures; all 48 frames identical after reopen.")


if __name__ == "__main__":
    main()
