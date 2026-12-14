"""The real exported JS under Node, plus independent standalone SVGs via librsvg."""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

root = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

def image(raw, size):
    return np.asarray(Image.frombytes("RGBA", size, raw, "raw", "BGRA").convert("RGB"))

def html(name, size, frames):
    f = root / (name + ".html")
    _, svg, _ = render.extract(f)
    return {n: image(raw, size) for n, raw in render.frames(f, svg, *size, 1, frames)}

def still(name, frame, size):
    svg = (root / f"{name}-{frame}.svg").read_text().replace("<defs>", '<g id="cam"></g><defs>')
    render.setup(svg, *size)
    return image(render.frame('[0,{}]')[1], size)

def run():
    size = (320, 192)
    for kind in ["calibration", "matte"]:
        frames = html(kind, size, range(49))
        assert len(frames) == 49
        for n, rgb in frames.items():
            t = n / 24
            # No use of project geometry, exported values or renderer transforms.
            width = 20*(t-1) if t <= 1 else 60*(t-1) if t <= 1.5 else 30+100*(t-1.5)
            right = 160+width+6*t
            top = 68-16*t
            white = rgb[:, :, 1] > 120
            y, x = np.nonzero(white)
            assert abs(y.min()-top) < 1.1 and y.max() == 107, (kind, n, y.min(), top, y.max())
            assert x.min() == 48 and abs(x.max()+1-right) < 1.1, (kind, n, x.min(), x.max(), right)
            assert abs(len(y)-(right-48)*(108-top)) < 180
            if kind == "matte":
                assert rgb[90, 70, 2] > 190 and rgb[90, 70, 0] < 100
            else:
                assert rgb[90, 70, 2] < 110 and rgb[90, 70, 0] > 200
            if n % 12 == 0:
                mask = still(kind, n, size)[:, :, 1] > 120
                assert np.count_nonzero(mask != white) < 35, (kind, n)
    print("PASS 98 interactive HTML frames + 10 standalone SVGs: width, lift, two overlapping controls, animated mask and fill")
    if (root / "Moon-Koi.html").exists():
        size = (800, 450)
        keys = [0, 12, 24, 36, 48, 60]
        samples = html("Moon-Koi", size, keys)
        board = Image.new("RGB", (1600, 1350))
        for i, key in enumerate(keys):
            frame = samples[key]
            diff = np.abs(still("Moon-Koi", key, size).astype(float) - frame.astype(float))
            assert diff.mean() < 6, (key, diff.mean())
            board.paste(Image.fromarray(frame), (800*(i%2), 450*(i//2)))
        assert len({samples[f].tobytes() for f in keys}) >= 5
        board.save(root / "Moon-Koi.png")
        print("PASS Moon-Koi: six original interactive frames independently compared to six standalone SVGs")

if __name__ == "__main__":
    run()
