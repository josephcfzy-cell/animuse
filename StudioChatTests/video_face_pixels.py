"""Raster check for the synthetic FaceRetarget24.swift fixture; not Vision QA.

Run from the repository root with Swift, Pillow and Playwright installed:
    export VIDEO_FACE_EVIDENCE="$(mktemp -d)"
    bash StudioChatTests/run.sh
    python3 StudioChatTests/video_face_pixels.py

Set CHROMIUM_BINARY to a local Chromium instead of Playwright's bundled browser
if needed. Use only the generated fixture, not arbitrary external HTML.
"""

import hashlib
import io
import os
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright


def measure(png: bytes) -> tuple[int, int, int]:
    counts = Image.open(io.BytesIO(png)).convert("RGB").getcolors(65536)
    assert counts is not None, "Unexpected photographic content in vector fixture"
    # The synthetic portrait uses three colours distinct from the sample rig.
    # Count only solid paths, not antialiased edges or SVG path strings.
    colors = {(171, 144, 252): 0, (40, 38, 64): 0, (207, 53, 122): 0}
    for n, color in counts:
        if color in colors:
            colors[color] += n
    return tuple(colors.values())


def main():
    scene = Path(os.environ["VIDEO_FACE_EVIDENCE"]).resolve() / "FaceRig.html"
    assert scene.exists() and scene.with_suffix(".animuse-pack").exists()
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=os.getenv("CHROMIUM_BINARY"),
            headless=True, args=["--disable-background-networking"])
        page = browser.new_page(viewport={"width": 1080, "height": 1920})
        page.route("**/*", lambda route: route.continue_()
                   if route.request.url == scene.as_uri() else route.abort())
        errors = []
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.goto(scene.as_uri())
        page.evaluate("window.Animuse.pause(); document.getElementById('play').style.display='none';")
        shots = []
        for frame in range(11, 22):
            page.evaluate("f => window.Animuse.render(f)", frame)
            png = page.locator("#stage").screenshot()
            shots.append((*measure(png), hashlib.sha256(png).digest()))
        browser.close()
    assert not errors, errors
    assert len(set(row[3] for row in shots[1:10])) == 9
    assert shots[0][3] == shots[10][3], "Motion leaked outside the clip"
    assert all(skin > 15000 and eye > 25 and lip > 100 for skin, eye, lip, _ in shots)
    assert shots[2][1] < shots[1][1] * .55, "Blink did not shrink eyes"
    assert shots[5][2] > shots[1][2] * 1.12, "Jaw did not open"
    print(f"PASS 11 Chromium frames, 9 distinct active frames; "
          f"eyes {shots[1][1]} → {shots[2][1]} px, lips {shots[1][2]} → {shots[5][2]} px")


if __name__ == "__main__":
    main()
