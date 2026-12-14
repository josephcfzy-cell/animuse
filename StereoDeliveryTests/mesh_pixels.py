"""Independent 3-D camera and TIFF audit. No Swift matrices or mesh outputs as oracle."""
import io
import json
import math
import sys
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

root = Path(sys.argv[1])
w, h = 640, 360
sources = {
    "red": (-0.37, 0.48, 0.72),
    "green": (0.05, 0.02, 0.0),
    "blue": (0.40, -0.45, -0.77),
}
metres_per_pixel = 20 * math.tan(math.pi / 6) / w
radius_pixels = h * 0.8 * 0.42
radius_m = metres_per_pixel * radius_pixels
focal = w / (2 * math.tan(math.pi / 6))


def eyes(stem, index):
    with zipfile.ZipFile(root / f"{stem}.zip") as z:
        return [
            np.asarray(Image.open(io.BytesIO(z.read(f"{side}/frame_{index:08d}.tiff"))).convert("RGBA"))
            for side in ["left", "right"]
        ]


def mask(p, color):
    r, g, b, a = np.moveaxis(p.astype(float), 2, 0)
    c = {
        "red": (r > 2.5 * g) & (r > 2.5 * b),
        "green": (g > 2.5 * r) & (g > 2.5 * b),
        "blue": (b > 2.2 * g) & (b > 2.2 * r),
        "magenta": (r > 3 * g) & (b > 3 * g) & (b > 0.5 * r),
    }[color]
    return c * a


def centroid(p, color):
    a = mask(p, color)
    v, u = np.indices(a.shape)
    assert a.sum() > 20 * 255, color
    return np.array([((u + 0.5) * a).sum(), ((v + 0.5) * a).sum()]) / a.sum()


def expected(frame, eye, source):
    # Pinhole is at (0,0,0) camera-relative, +Z away from the eye.
    # yaw/pitch/roll transform the camera basis; eye spacing translates
    # in camera-right, never world X. We integrate the analytically
    # projected flat marking's polygon, not the model's midpoint.
    a, b, c = np.deg2rad((0, 0, 0) if frame == 0 else (4, -5, 14))
    z = 0 if frame == 0 else 0.6
    u = np.array([math.cos(a), 0, -math.sin(a)])
    v = np.array([-math.sin(a) * math.sin(b), math.cos(b), -math.cos(a) * math.sin(b)])
    right = math.cos(c) * u + math.sin(c) * v
    down = math.cos(c) * v - math.sin(c) * u
    forward = np.array([math.sin(a) * math.cos(b), math.sin(b), math.cos(a) * math.cos(b)])
    delta = 0.2 * eye
    position = np.array([0, 0, z]) + right * delta
    pts = []
    for x, y in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
        cx, cy, cz = source
        q = 0.19 / math.sqrt(2)
        world = np.array([(cx+x*q)*radius_m, -(cy+y*q)*radius_m, 10-cz*radius_m]) - position
        depth = forward @ world
        pts.append([w/2 + focal*((right @ world)/depth+delta/10),
                    h/2 + focal*(down @ world)/depth])
    q = np.array(pts)
    n = np.roll(q, -1, axis=0)
    edge = q[:, 0] * n[:, 1] - q[:, 1] * n[:, 0]
    return np.sum((q + n) * edge[:, None], axis=0) / (3 * edge.sum())


errors = []
disparity_error = []
vertical = []
for i in range(4):
    la, ra = eyes("mesh-original", i)
    ls, rs = eyes("mesh-swapped", i)
    l0, r0 = eyes("mesh-zero", i)
    lp, rp = eyes("mesh-reopened", i)
    assert np.array_equal(ls, ra) and np.array_equal(rs, la)
    assert np.array_equal(lp, la) and np.array_equal(rp, ra)
    assert np.array_equal(l0, r0)
    assert la.shape == ra.shape == (h, w, 4)
    if i not in [0, 3]:
        continue
    for color, source in sources.items():
        left, right = (centroid(data, color) for data in (la, ra))
        # Select the signed front/zero/back disparity in a *single* mesh layer.
        if i == 0:
            if color == "red":
                assert left[0]-right[0] > 2.0
            if color == "green":
                assert abs(left[0]-right[0]) < 0.35
            if color == "blue":
                assert left[0]-right[0] < -1.8
        e = expected(i, -1, source), expected(i, 1, source)
        errors += [float(np.linalg.norm(left - e[0])), float(np.linalg.norm(right - e[1]))]
        disparity_error += [abs((left[0]-right[0])-(e[0][0]-e[1][0]))]
        vertical += [abs(left[1]-right[1])]
assert max(errors) < 1.3, errors
assert max(disparity_error) < 0.9, disparity_error
# A tilted 192-pixel carrier is sampled twice. Pixel centroids can
# differ by half a production pixel despite zero geometric Y disparity.
# StereoDeliveryTests/Checks.swift separately checks the analytic camera.
assert max(vertical) < 0.60, vertical

# With unchanged authored geometry and frame, each eye shows a different
# amount of the pink marking beneath the neutral mesh blocker.
l, r = eyes("mesh-original", 0)
hidden_delta = abs(float(mask(l, "magenta").sum() - mask(r, "magenta").sum())) / 255
assert hidden_delta > 5, hidden_delta

stats = []
for eye, data in enumerate(zip(eyes("mesh-focus-front", 0), eyes("mesh-focus-back", 0))):
    def edge(image, color, pos):
        x, y = expected(0, eye*2-1, pos)
        alpha = image[round(y)-23:round(y)+23, round(x)-23:round(x)+23, 3]
        return int(((alpha >= 18) & (alpha <= 237)).sum())
    n1, n2 = [edge(p,"red",sources["red"]) for p in data]
    f1, f2 = [edge(p,"blue",sources["blue"]) for p in data]
    assert n2 > n1 + 18, (n1, n2, f1, f2)
    assert f1 > f2 + 18, (n1, n2, f1, f2)
    stats.append(dict(eye=eye, near_edge=[n1,n2], far_edge=[f1,f2]))

l1,r1 = eyes("mesh-original", 2)
l2,r2 = eyes("mesh-shutter", 2)
motion = [int(np.any(a != b, axis=2).sum()) for a,b in [(l1,l2),(r1,r2)]]
assert min(motion) > 180, motion
lf, rf = eyes("mesh-fields", 2)
assert lf.shape == rf.shape == (576,720,4) and not np.array_equal(lf, rf)
assert np.count_nonzero(lf[:, :, 3]) > 100

report = {
    "decoded_tiff": 40,
    "independently_projected_centroids": len(errors),
    "max_centroid_error_px": max(errors),
    "max_disparity_error_px": max(disparity_error),
    "max_vertical_disparity_px": max(vertical),
    "eye_differential_occlusion_px_equivalent": hidden_delta,
    "focus_edge_pixels": stats,
    "shutter_changed_pixels": motion,
}
print(json.dumps(report, indent=2))
(root / "mesh-pixels.json").write_text(json.dumps(report, indent=2) + "\n")
