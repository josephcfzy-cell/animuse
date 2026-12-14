"""Inspect real HTML+JS evaluated frames. Not an Apple renderer or Xcode run."""
import hashlib
import os
import subprocess
import sys
from pathlib import Path
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1])


def timeline(name, w, h, count):
    html = root / f'{name}.html'
    _, svg, data = render.extract(html)
    assert (data['w'], data['h'], data['fps'], data['n']) == (w, h, 24, count + 1)
    for f, pixels in render.frames(html, svg, w, h, 1, range(count)):
        yield f, Image.frombytes("RGBA", (w, h), pixels, "raw", "BGRA"), pixels


# Two unambiguous, flat rectangles. At a support mark the whole width
# must remain stationary; middle swing must have lifted the other shoe.
probes = 0
for f, im, _ in timeline("Sole-Probe", 360, 220, 48):
    x = 120 + (f // 12) * 40
    expected = (238, 102, 68, 255) if f // 12 % 2 == 0 else (51, 153, 255, 255)
    scan = [xx for xx in range(im.width) if im.getpixel((xx, 172)) == expected]
    assert scan == list(range(x - 5, x + 15)), (f, scan, expected)
    if f % 12 == 6:
        assert sum(im.getpixel((xx, 172))[3] > 160 for xx in range(im.width)) == 20
        assert sum(im.getpixel((xx, 160))[3] > 160 for xx in range(im.width)) == 20
    probes += 1
assert probes == 48
print("PASS 48 sole scanlines, exact 20px width and contact color; four independently lifted midsteps")

# Optional screenable preview of the verified frames, without adding motion
# or audio in post. Do not claim this is the iPhone's AVAssetWriter output.
movie = None
if os.getenv("GAIT_MOVIE") == "1":
    movie = subprocess.Popen([
        "ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "640x360",
        "-r", "24", "-i", "-", "-an", "-c:v", "libx264", "-threads", "2", "-pix_fmt", "yuv420p",
        "-crf", "15", "-movflags", "+faststart", str(root / "Harbor-Stride.mp4")
    ], stdin=subprocess.PIPE)

try:
    headings, contacts, flight, unique = 0, 0, 0, set()
    for i, im, pixels in timeline("Harbor-Stride", 640, 360, 96):
        unique.add(hashlib.sha256(pixels).digest())
        direction = 1 if i < 56 else -1
        f = i if direction == 1 else i - 56
        period = 12 if direction == 1 else 8
        local = min(f, 4 * period)
        base = 216 if direction == 1 else 408
        x = base + direction * (48 * local // period)
        face = im.crop((x - 40, 119, x + 40, 165))
        iris = [xx - 40 for xx in range(80) for y in range(46) if face.getpixel((xx, y))[:3] == (69, 246, 213)]
        if 21 <= f < 24:
            assert not iris, (i, iris)
        else:
            assert len(iris) > 30 and min(xx * direction for xx in iris) > 10, (i, iris)
        headings += 1
        anchor = base + direction * (48 * (local // period) + 24)
        if direction == -1 and any(abs(f - q) <= 1 for q in [8, 16, 24]):
            flight += 1
            if f % period == 0:
                # During run flight both shins have risen off the nominal
                # ankle line. Test the very last pixel of the shoes.
                assert all(im.getpixel((xx, 298))[:3] not in {(199, 137, 92), (243, 185, 109)}
                           for xx in range(x - 48, x + 48)), i
        else:
            color = (243, 185, 109) if (local // period) % 2 == 0 else (199, 137, 92)
            scan = [im.getpixel((anchor + direction * u, 298))[:3] for u in range(-6, 15)]
            assert sum(c == color for c in scan) > 15, (i, anchor, scan)
            contacts += 1
        if movie: movie.stdin.write(pixels)
    assert headings == 96 and contacts == 87 and flight == 9 and len(unique) >= 82, (headings, contacts, flight, len(unique))
    print("PASS Harbor-Stride:", headings, "direction/eye checks,", contacts, "sole scanlines,",
          flight, "flight frames including 3 pixel-tested peak flights,", len(unique), "unique frames")
finally:
    if movie:
        movie.stdin.close()
        assert movie.wait() == 0

page = root / "Harbor-Stride.html"
_, svg, data = render.extract(page)
render.board(page, svg, data, root / "Harbor-Stride-Frames.png", 1, [0, 6, 16, 28, 35, 48, 60, 72, 85])
