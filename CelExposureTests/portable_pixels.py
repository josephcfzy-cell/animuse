"""Independent frame oracle: evaluate the shipping HTML/SVG with Node and librsvg."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402


def line(pixels, row):
    rgba = pixels[4*384*row:4*384*(row+1)]
    return [x for x, a in enumerate(rgba[3::4]) if a > 127], rgba


def main():
    out = Path(sys.argv[1])
    views = {}
    for goal in ["Before", "After", "Edited"]:
        html = out / ("T16-" + goal + ".html")
        _, svg, data = render.extract(html)
        assert (data["w"],data["h"],data["fps"],data["n"]) == (384,216,24,49)
        pixels = dict(render.frames(html,svg,384,216,1,[]))
        assert list(pixels) == list(range(48))
        for f,raw in pixels.items():
            start = 4 if 4 <= f < 12 else (14 if 14 <= f < 22 else -1)
            if goal != "Before" and start >= 0:
                center,color = 64 + 72*((f-start)//2), (243,78,38)
            elif goal != "Before" and 24 <= f < 28:
                center,color = 350, (43,195,115)
            else:
                center,color = (32 if f < 24 else 320), (39,88,245)
            active,p = line(raw,108)
            assert active == list(range(center-16,center+16)), (goal,f,active)
            b,g,r,a = p[4*center:4*center+4]
            assert (r,g,b,a) == color+(255,), (goal,f,r,g,b,a)
            yellow,profile = line(raw,60)
            if goal == "Edited" and f in [6,7,16,17]:
                assert yellow == list(range(120,152))
                assert tuple(profile[4*136:4*136+4]) == (59,206,255,255)
            else:
                assert not yellow, (goal,f,yellow)
        views[goal] = pixels
    changed = lambda a,b: [f for f in range(48) if views[a][f] != views[b][f]]
    assert changed("Before","After") == [*range(4,12),*range(14,22),*range(24,28)]
    assert changed("After","Edited") == [6,7,16,17]
    print("T16 OUTPUT: 144 Node + librsvg frames checked; 20 inserted/overlaid frames; editing one shared drawing changes only 6,7,16,17")


if __name__ == "__main__":
    main()
