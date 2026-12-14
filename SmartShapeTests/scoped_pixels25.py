"""Sample 49 frames rendered by the real JS runtime and 5 independent SVGs.

Input: SmartShapeTests output or ANIMUSE_CRAFT_EVIDENCE/R13-Scoped from the
production controller test. No JSON, channel, gradient or handle data is read.
"""
import numpy as np
from PIL import Image
from pixels import root, html, still


def verify():
    size = (320, 192)
    images = html("scoped", size, range(49))
    assert len(images) == 49 and len({a.tobytes() for a in images.values()}) == 49
    high, drift, tested = 0.0, 0.0, 0
    x = (np.arange(6, 114) + 0.5) / 120
    stops = np.array([0.0, 0.5, 1.0])
    for n, rgb in images.items():
        phase = n / 24 - 1
        pos, neg = max(0, phase), max(0, -phase)
        # The original keyed ramp advances one unit per channel per frame.
        base = np.array([[48+n, 80+n, 112+n], [96+n, 128+n, 160+n], [144, 176, 208]], dtype=float)
        for origin, local in [(24, True), (176, False)]:
            colors = base.copy()
            colors[:, 0] += 150 * pos
            if local:
                colors[:, 0] -= 100 * pos
                colors[1, 0] -= 40 * pos
                colors[0, 2] += 90 * neg
            colors = colors.clip(0, 255)
            expected = np.stack([np.interp(x, stops, ch) for ch in colors.T], axis=-1)
            region = rgb[30:114, origin + 6:origin + 114].astype(float)
            error = np.abs(region - expected)
            high = max(high, error.max())
            assert error.max() <= 2.1, (n, origin, error.max())
            tested += region.shape[0] * region.shape[1]
            # Neither tile inherits the pressure pen's stroke colour/width.
            assert tuple(rgb[78, origin-1]) == (216, 216, 216)
            assert tuple(rgb[78, origin-4]) == (0, 0, 0)
        pen = rgb[152, 159].astype(float)
        assert np.max(np.abs(pen - [32+150*neg, 96, 128])) <= 1.5, (n, pen)
        occupied = np.flatnonzero(rgb[128:177, 159, 2] > 64)
        assert abs(len(occupied) - (10+12*pos)) <= 1.1, (n, occupied)
        if n % 12 == 0:
            compare = still("scoped", n, size)
            mean = np.abs(compare.astype(float)-rgb.astype(float)).mean()
            assert mean < 0.1, (n, mean)
            drift = max(drift, mean)
    Image.fromarray(np.hstack([images[i] for i in (0, 24, 48)])).save(root / "scoped.png")
    print(f"PASS R13: 49 distinct JS frames, {tested:,} analytic gradient pixels "
          f"(max RGB error {high:.3f}/255), isolated pressure pen, 5 SVG comparisons "
          f"(max frame mean delta {drift:.5f}/255).")


if __name__ == "__main__":
    verify()
