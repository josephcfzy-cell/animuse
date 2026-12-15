"""Independent browser pixel and archive checks, not a desktop Moho claim."""
import io
import json
import math
import os
from pathlib import Path
import random
import shutil
import sys
import zipfile

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1]).resolve()
manifest = json.loads((root / "frames.json").read_text(encoding="utf-8"))
assert len(manifest) == 24
with zipfile.ZipFile(root / "Mouth.moho") as archive:
    documents = [name for name in archive.namelist() if name in {"project.json", "Project.mohoproj"}]
    assert len(documents) == 1, archive.namelist()
    main = json.loads(archive.read(documents[0]))
    holders = [main]
    flags = []
    while holders:
        holder = holders.pop()
        if not isinstance(holder, dict):
            continue
        if holder.get("type") == "SwitchLayer":
            flags.append(holder.get("switch_interpolation"))
        for item in holder.values():
            if isinstance(item, list):
                holders.extend(x for x in item if isinstance(x, dict))
            if isinstance(item, dict):
                holders.append(item)
    assert flags == [True], flags

# Different stroke-free fills expose an accidental opacity cross-fade.
# The measured shape is close to a circle, but its actual boundary is Bézier.
yy, xx = np.indices((120, 220))
worst = 0.0
def raster(page, frame, flavor):
    arr = np.asarray(Image.open(io.BytesIO(page.screenshot())).convert("RGB"), dtype=float)
    assert arr.shape == (120, 220, 3), arr.shape
    red_score = arr[:, :, 0] - arr[:, :, 2]
    blue_score = arr[:, :, 2] - arr[:, :, 0]
    score, opposite = (red_score, blue_score) if frame["red"] else (blue_score, red_score)
    assert not np.any(opposite > 6), (flavor, frame, "second child painted")
    opacity = np.maximum(score, 0) / (204 if frame["red"] else 215)
    amount = opacity.sum()
    assert amount > 500, (flavor, frame, amount)
    x = ((xx + 0.5) * opacity).sum() / amount
    y = ((yy + 0.5) * opacity).sum() / amount
    radius = math.sqrt(amount / math.pi)
    global worst
    error = math.hypot(x-frame["x"], y-60)
    worst = max(worst,error)
    assert error < 0.12 and abs(radius-frame["radius"]) < .11, (flavor, frame, x, y, radius, error)
    return arr

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM") or shutil.which("chromium"),headless=True)
    c = browser.new_context(viewport={"width":220,"height":120},device_scale_factor=1)
    h = c.new_page()
    h.goto((root/"Mouth.html").as_uri())
    h.evaluate("document.querySelector('#play').style.display='none'; document.body.style.background='#fff'")
    svg = c.new_page()
    frames = manifest[:]
    random.Random(48).shuffle(frames)
    results = {}
    peak_rgb = affected_pixels = 0
    for frame in frames:
        i = frame["frame"]
        h.evaluate("i => window.Animuse.render(i)",i)
        actual = raster(h,frame,"HTML")
        svg.goto((root / f"{i:02}.svg").as_uri())
        expected = raster(svg,frame,"SVG")
        diff = np.abs(actual-expected)
        changed = int(np.count_nonzero(np.any(diff != 0,axis=2)))
        peak = int(diff.max())
        # SVG retains full matrix precision; the portable player's matrices
        # are rounded. Allow only a small fringe on anti-aliased boundaries.
        assert peak <= 5 and changed <= 55, ("HTML/SVG pixel mismatch", i, peak, changed)
        peak_rgb = max(peak_rgb,peak)
        affected_pixels += changed
        results[i] = actual.tobytes()
    assert len(set(results.values())) == 23  # identical first and last existing key pose
    for i in reversed(range(24)):
        h.evaluate("i => window.Animuse.render(i)",i)
        assert raster(h,manifest[i],"revisit").tobytes() == results[i], ("history dependent", i)
    browser.close()
print(f"PASS 24 HTML + 24 standalone SVG + 24 reverse-seek frames, max centroid error {worst:.4f}px; HTML/SVG RGB difference ≤{peak_rgb}/255 on {affected_pixels} pixel samples; .moho flag verified")
