"""Validate production packs without a browser or GPU; do not call this a native run."""
import base64
import binascii
import io
import json
import sys
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

directory = Path(sys.argv[1])
frames = {}
for scene, count in {"cross": 1, "near": 1, "band": 1, "eye": 1, "warp": 5, "scene": 12}.items():
    with zipfile.ZipFile(directory / f"{scene}.animuse-pack") as z:
        doc = json.loads(z.read("project.json"))
    html = (directory / f"{scene}.html").read_text()
    layers = {l["id"]: l for l in doc["layers"]}
    assets = {a["id"]: a for a in doc["assets"]}
    root = next(l for l in doc["layers"] if "meshStage" in l)
    stage = root["meshStage"]
    assert len(root["childIDs"]) == stage["frames"] == count
    if scene == "scene":
        assert len(stage["scene"]["objects"]) == 2
        assert stage["scene"]["camera"]["travel"] != [0, 0, 0]
        assert len(stage["scene"]["primary"]["keys"]) == 4
    assert len(set(stage["checksums"])) == count
    for f, child in enumerate(root["childIDs"]):
        b64 = assets[layers[child]["assetID"]]["pngBase64"]
        data = base64.b64decode(b64, validate=True)
        assert b64 in html
        assert data == (directory / f"{scene}-{f}.png").read_bytes()
        assert binascii.crc32(data) == stage["checksums"][f]
        png = Image.open(io.BytesIO(data))
        assert png.mode == "RGBA" and "srgb" in png.info and png.size == (stage["side"],)*2
        assert png.getchannel("A").getextrema()[1] == 255
        frames[scene, f] = png.copy()

# At exactly the same sample, near clipping removes the foremost surface
# and reveals the opposite object. A static painter's order cannot do this.
a, b, c = (np.array(frames[k, 0], dtype=int) for k in ("cross", "near", "band"))
assert (a[96, 82, 0] > a[96, 82, 2] and a[96, 110, 2] > a[96, 110, 0])
assert (b[96, 82, 0] < b[96, 82, 2] and b[96, 110, 2] < b[96, 110, 0])
assert b[96, 96, 3] == 0 and c[:, :, 3].sum() < b[:, :, 3].sum() < a[:, :, 3].sum()

# Independent eight-constraint homography (not the production diagonal
# intersection weighting). Compare EVERY fully interior pixel of the
# trapezoid, on both sides of the diagonal, with the input UV color ramp.
A, B = [], []
for (x, y), (u, v) in zip([(0.36, 0.15), (0.60, 0.15), (0.90, 0.85), (0.10, 0.85)],
                          [(0, 0), (1, 0), (1, 1), (0, 1)]):
    A.extend([[x, y, 1, 0, 0, 0, -x*u, -y*u], [0, 0, 0, x, y, 1, -x*v, -y*v]])
    B.extend([u, v])
H = np.append(np.linalg.solve(A, B), 1).reshape(3, 3)
Y, X = np.indices((192, 192))
U, V, W = np.einsum("ab,bij->aij", H, np.array([(X+.5)/192, (Y+.5)/192, np.ones_like(X)]))
uv = np.stack([U/W, V/W], axis=-1)
interior = ((uv > 0.02) & (uv < 0.98)).all(axis=-1) & (W > 0)
observed = np.array(frames["warp", 4])[:, :, :2]
error = np.abs(observed[interior] - (256*uv[interior]-2))
assert interior.sum() > 9000 and error.max() <= 1.01, (interior.sum(), error.max())
print(f"PASS 6 packs / {len(frames)} unique sRGB frames vs embedded HTML + CRC; "
      f"inverse homography {interior.sum()} interior pixels, worst RG error {error.max():.3f}/255")

# A glanceable test sheet made exclusively from the saved PNGs.
sheet = Image.new("RGB", (1200, 1270), "#0c1121")
draw = ImageDraw.Draw(sheet)
def font(size, bold=False):
    try:
        return ImageFont.truetype("DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf", size)
    except OSError:
        return ImageFont.load_default()

draw.text((37, 24), "ANIMUSE    /    DEPTH + MOTION", fill="#e8eefb", font=font(30, True))
draw.text((38, 71), "CPU projection    •    exported sRGB samples    /    24 fps", fill="#afc9e8", font=font(20))
for row, group in enumerate([
    [("scene", 0, "Three objects   /   00"), ("scene", 6, "Crossing   /   06"), ("scene", 11, "Camera move   /   11")],
    [("cross", 0, "Shared depth"), ("near", 0, "Near 3.09"), ("band", 0, "Near 3.09   /   Far 3.20")],
    [("warp", 0, "Quad   /   00"), ("warp", 2, "Interpolation   /   02"), ("warp", 4, "Projective UV   /   04")],
]):
    for col, (name, frame, label) in enumerate(group):
        x, y = 36 + col*384, 120 + row*382
        im = frames[name, frame]
        tile = Image.new("RGB", im.size, "#161f35")
        tile.paste(im, mask=im.getchannel("A"))
        sheet.paste(tile.resize((344, 344), Image.Resampling.LANCZOS), (x, y))
        draw.text((x+10, y+9), label, fill="#dbecfa", font=font(18, True))
sheet.save(directory / "mesh-scene-proof.png")
