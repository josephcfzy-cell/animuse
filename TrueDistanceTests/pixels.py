"""Decode actual browser SVG/HTML frames and the repository's offline player."""
from pathlib import Path
import io
import os
import shutil
import sys

from PIL import Image
from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # noqa: E402

root = Path(sys.argv[1]).resolve()
red, blue = (255, 0, 0), (0, 0, 255)
names = ("legacy", "parallel", "perspective", "pan", "pan3D", "group", "group3D",
         "local", "local3D", "byZ", "byZ3D", "authored", "authored3D", "travel", "travel3D", "return", "return3D")
errors = []


def expected(name, frame):
    if name.startswith("authored"):
        return blue
    if name == "legacy" or name.startswith("byZ"):
        return red
    if name.startswith("return"):
        return red if 6 < frame < 18 else blue
    if name.startswith("pan"):
        return red if frame < 12 else blue
    return blue if frame < 13 else red


def check(image, name, frame):
    target = expected(name, frame)
    for xy in ((192, 108), (170, 80), (215, 130)):
        color = image.getpixel(xy)
        assert color == target, (name, frame, xy, color, target)


def shot():
    return Image.open(io.BytesIO(page.screenshot())).convert("RGB")


browser_count = offline_count = 0
with sync_playwright() as pw:
    browser = pw.chromium.launch(
        executable_path=os.environ.get("DISTANCE_BROWSER") or shutil.which("chromium"),
        args=["--disable-gpu", "--disable-dev-shm-usage"], headless=True)
    page = browser.new_page(viewport={"width":384, "height":216}, offline=True)
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    for name in names:
        path = root / (name + ".html")
        page.goto(path.as_uri())
        page.evaluate("document.getElementById('play').style.display='none'")
        for frame in (24, 0, 13, 12, 11, 14, 0):
            page.evaluate("f => window.Animuse.render(f)", frame)
            check(shot(), name, frame)
            browser_count += 1
        for frame in (0, 12, 13, 24):
            page.goto((root / f"{name}-{frame}.svg").as_uri())
            check(shot(), name, frame)
            browser_count += 1
        if name != "perspective" and not name.endswith("3D"):
            _, svg, _ = render.extract(path)
            for frame, raw in render.frames(path, svg, 384, 216, 1, [24,0,13,12,11,14,0]):
                check(Image.frombytes("RGBA", (384,216), raw, "raw", "BGRA").convert("RGB"), name, frame)
                offline_count += 1
    browser.close()
assert not errors, errors
print(f"PASS {browser_count} Chromium SVG / HTML frames, {offline_count} offline SVG frames with occlusion flips")
