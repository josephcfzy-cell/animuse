"""Compare real Animuse SVG exports after independent Inkscape rasterization.

Run with --chat <ANIMUSE_PERFORMANCE_EVIDENCE> and/or --shelf <LINKED_SCENE_OUTPUT>.
This script only inspects and renders frames; it never builds a replacement scene.
"""
import argparse
from pathlib import Path
import subprocess
import xml.etree.ElementTree as XML

from PIL import Image, ImageChops


def raster(folder, stem, scale=1):
    source = folder / (stem + ".svg")
    target = folder / (stem + ".png")
    root = XML.parse(source).getroot()
    for element in root.iter():
        assert not element.tag.endswith("script")
        for attr, value in element.attrib.items():
            if attr.endswith("href"):
                assert value.startswith(("#", "data:image/png;base64,"))
    subprocess.run(
        ["inkscape", str(source), "--export-area-page", "--export-dpi=" + str(96 * scale),
         "--export-filename=" + str(target)],
        check=True, timeout=30, capture_output=True,
    )
    with Image.open(target) as image:
        rgba = image.convert("RGBA")
        assert rgba.size == (int(root.attrib["width"]) * scale, int(root.attrib["height"]) * scale)
        return rgba


def aligned(master, shot, dx):
    w, h = master.size
    a = master.crop((max(0, -dx), 0, min(w, w - dx), h))
    b = shot.crop((max(0, dx), 0, min(w, w + dx), h))
    # Inkscape may quantize at an edge differently after translation; exact
    # geometry and the enclosed colour values should still match.
    diff = ImageChops.difference(a, b)
    assert max(high for low, high in diff.getextrema()) <= 2, (dx, diff.getextrema())


def chat_checks(folder):
    old = {name: raster(folder / "C09", name) for name in ["A", "B-before", "B-after"]}
    aligned(old["A"], old["B-after"], -7)
    assert old["B-before"].getpixel((213, 75)) != old["B-after"].getpixel((213, 75))
    assert old["B-before"].getpixel((100, 60)) != old["B-after"].getpixel((100, 60))

    name = folder / "C09-Linked"
    frames = {stem: raster(name, stem) for stem in [
        "Master0", "Master2", "Master-next", "A0", "A25", "A-local", "A-next",
        "A-restored", "B15", "B-next",
    ]}
    for master, shot, dx in [
        ("Master0", "A0", 7), ("Master2", "A25", 7), ("Master2", "B15", -7),
        ("Master-next", "B-next", -7), ("Master-next", "A-restored", 7),
    ]:
        aligned(frames[master], frames[shot], dx)
    for key in ["A0", "A25", "A-local", "B15"]:
        assert frames[key].getpixel((100, 60))[:3] == (16, 32, 68), key
    for key in ["A-next", "B-next", "A-restored"]:
        assert frames[key].getpixel((100, 60))[:3] == (45, 112, 61), key
    pixels = {}
    for key, x in {"A0":214, "A25":239, "A-local":239, "A-next":239, "A-restored":239, "B-next":225}.items():
        pixels[key] = frames[key].getpixel((x, 75))[:3]
    r,g,b = pixels["A0"]
    assert r > 220 and g > 185 and b < 110, pixels
    r,g,b = pixels["A25"]
    assert r < 155 and g > 190 and b > 207, pixels
    for key in ["A-local","A-next"]:
        r,g,b = pixels[key]
        assert r > 225 and g < 110 and b < 130, pixels
    for key in ["A-restored","B-next"]:
        r,g,b = pixels[key]
        assert r > 203 and g > 142 and b > 208, pixels
    print("PASS C09: 13 rasterized chat frames; 6 registered A/B comparisons, retained red override and restored master lighting:", pixels)


def shelf_checks(folder):
    location = folder / "Beacon"
    matches = []
    for base in ["00-Master", "00-Master-revised", "01-Before", "01-After", "02-Before", "02-After"]:
        for suffix in ["", "-late"]:
            image = raster(location, base + suffix, scale=2)
            assert image.size == (960, 540)
            assert image.getextrema()[-1] == (255, 255), base
    for shot in ["01", "02"]:
        for suffix in ["", "-late"]:
            left, right = [Image.open(location / (shot + "-" + key + suffix + ".png")).convert("RGB")
                           for key in ("Before", "After")]
            changed = sum(1 for pixel in ImageChops.difference(left,right).getdata() if max(pixel) >= 10)
            # Local sail remains on the same side of the bay, despite the new sky.
            red = (226,108,101)
            def sail(img):
                return {index for index, value in enumerate(img.getdata()) if value == red}
            mask = sail(left)
            assert len(mask) > 1000 and mask == sail(right), (shot, suffix, len(mask))
            center = sum(index % left.width for index in mask) / len(mask)
            assert (center < 360 if shot == "01" else center > 580), center
            assert changed > 65000, changed
            matches.append((shot + suffix, changed, len(mask)))
    print("PASS C09: 12 native shelf SVG frames at 960x540, before/after pixels and exact matching local sail masks:", matches)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--chat", type=Path)
    parser.add_argument("--shelf", type=Path)
    args = parser.parse_args()
    assert args.chat or args.shelf
    if args.chat:
        chat_checks(args.chat.resolve())
    if args.shelf:
        shelf_checks(args.shelf.resolve())
