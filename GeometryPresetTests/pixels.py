#!/usr/bin/env python3
"""Decode real SVG pixels in offline Chromium."""
from pathlib import Path
import os
import sys
from PIL import Image
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1]).resolve()
WIDTH, HEIGHT = 768, 360
centers = [(108,100), (292,100), (476,100), (660,100), (174,262), (384,262)]
fills = [(255,174,107), (114,199,200), (237,118,150), (155,167,255), (252,213,121), (116,219,172)]
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.getenv("CHROMIUM_BINARY"), args=["--no-sandbox"])
    page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT}, offline=True)
    for stem in ("Shapes-Workshop", "Shapes-Moved-Anchor"):
        page.goto((root / f"{stem}.svg").as_uri())
        page.screenshot(path=root / f"{stem}.png", animations="disabled")
    browser.close()

first = Image.open(root / "Shapes-Workshop.png").convert("RGB")
changed = Image.open(root / "Shapes-Moved-Anchor.png").convert("RGB")
assert first.size == changed.size == (WIDTH, HEIGHT)
assert [first.getpixel(xy) for xy in centers] == fills
assert first.getpixel((10,10)) == (21, 28, 39)
spiral = [(x,y) for y in range(203,322) for x in range(516,673) if first.getpixel((x,y)) == (255,156,201)]
assert len(spiral) > 200
toggle = [(x,y) for y in range(HEIGHT) for x in range(WIDTH) if first.getpixel((x,y)) != changed.getpixel((x,y))]
assert len(toggle) > 600
assert all(40 <= x <= 180 and 45 <= y <= 155 for x,y in toggle)
print(f"PASS Chromium: exact fills at six positions, {len(spiral)} open spiral ink pixels, {len(toggle)} localized changed pixels after point editing")
