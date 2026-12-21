"""Decode production SVG stills and range archives; independent Gaussian-area oracle."""
import io
import math
import os
from pathlib import Path
import shutil
import sys
import zipfile

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

root = Path(sys.argv[1]).resolve()
W, H = 192, 128
opacity = .8 * .75 * .7 * .8 * .8 * .9
outside = (-20, 25, -3, 101)
inside = (60, 31, 81, 85)


def alpha_reference(frame, boxes):
    """Integrate Gaussian coverage over the authored rectangles in pixel space."""
    focus = 16 - 11 * frame / 12
    sigma = min(36, 24 * abs(10 / 16 - 10 / focus))
    x, y = np.arange(W) + .5, np.arange(H) + .5

    def factor(rows, low, high):
        if sigma < .25:
            return ((rows >= low) & (rows < high)).astype(float)
        d = sigma * math.sqrt(2)
        return np.array([(math.erf((high-p)/d) - math.erf((low-p)/d)) / 2 for p in rows])

    coverage = np.zeros((H, W))
    for x1, y1, x2, y2 in boxes:
        coverage += np.outer(factor(y, y1, y2), factor(x, x1, x2))
    return coverage * opacity * 255


def rgb_alpha(page, path):
    page.goto(path.as_uri(), wait_until="load")
    return np.asarray(Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert("RGBA"), dtype=np.int16)


checks = 0
max_error = max_equivalent_error = 0
min_visible_spill = 255
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM") or shutil.which("chromium"), headless=True)
    page = browser.new_page(viewport={"width": W, "height": H}, device_scale_factor=1)
    for label in ("parallel", "pinhole"):
        with zipfile.ZipFile(root/(label+"-frames.zip")) as z:
            frames = sorted(n for n in z.namelist() if n.endswith(".svg"))
            assert len(frames) == 13 and z.testzip() is None, frames
            for frame in (0, 6, 12):
                assert z.read(frames[frame]) == (root/f"{label}-deep-{frame}.svg").read_bytes()

        first = None
        for frame in (0, 12, 6, 0):
            deep, simple, trimmed = (
                rgb_alpha(page, root/f"{label}-{kind}-{frame}.svg")
                for kind in ("deep", "equiv", "cropped")
            )
            target = alpha_reference(frame, [outside, inside])
            no_outside = alpha_reference(frame, [inside])
            alpha = deep[:,:,3]
            peak = float(np.max(np.abs(alpha-target)))
            max_error = max(max_error, peak)
            equivalence = int(np.max(np.abs(alpha-simple[:,:,3])))
            max_equivalent_error = max(max_equivalent_error, equivalence)
            assert peak <= 4.5, (label, frame, peak, float(np.max(np.abs(simple[:,:,3]-target))))
            assert equivalence <= 3, (label, frame, equivalence)
            assert np.max(np.abs(trimmed[:,:,3]-no_outside)) <= 4.5, (label, frame)
            painted = alpha >= 8
            assert np.all(deep[painted,0] >= 252) and np.all(deep[painted,1:3] == 0), "source RGB leaked into Alpha mask"
            checks += alpha.size
            if frame == 0:
                assert alpha[64,1] == 0 and alpha[64,70] >= 60
                if first is None: first = deep
                else: assert np.array_equal(first,deep), "seek leaks earlier mask state"
            if frame == 12:
                spill = int(alpha[64,1] - trimmed[64,1,3])
                min_visible_spill = min(min_visible_spill, spill)
                assert spill >= 6 and 6 < target[64,1]-no_outside[64,1] < 15, (label, spill)
    browser.close()
print(f"PASS {checks} decoded Alpha pixels, peak {max_error:.3f}/255 vs independent analytic response, "
      f"matched flattened visual control within {max_equivalent_error}/255, offscreen contribution {min_visible_spill}/255, "
      "two lens modes and real 13-frame ZIP readback.")
