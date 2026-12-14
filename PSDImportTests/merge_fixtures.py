"""Photoshop layer hierarchy changes for the reviewed structural merge.
Run with Python 3, psd-tools 1.28, NumPy and Pillow. Each version is a fresh
PSD, not a serialization of the editor's own project or a flattened oracle.
"""
from PIL import Image, ImageDraw
from psd_tools import PSDImage
from psd_tools.constants import Compression as C, BlendMode as Blend, Tag
from vector_fixtures import W, H, ROOT, masked, ellipse, box


def make(version):
    new = version != "rankA"
    pose = version == "rankPose"
    swapped = version in ("rankB", "rankPose")
    doc = PSDImage.new("RGBA", (W, H), (0, 0, 0, 0))

    def put(parent, name, uid, rect, color):
        x, y, w, h = rect
        value = parent.create_pixel_layer(Image.new("RGBA", (w, h), color),
                                          left=x, top=y, name=name, compression=C.RLE)
        value.tagged_blocks.set_data(Tag.LAYER_ID, uid)
        return value

    if new:
        # Enlarges the union of bounds; re-fitting a second time would shift
        # every previously registered plane eight pixels in the final view.
        put(doc, "Backdrop", 307, (0, 0, W, H), (16, 24, 61, 255))
    stage = doc.create_group(name="Stage", blend_mode=Blend.NORMAL)
    stage.tagged_blocks.set_data(Tag.LAYER_ID, 300)
    sky = (70, 72, 157, 215) if version == "rankD" else (19, 105, 130, 215)
    put(stage, "Panel", 301, (8, 5, 144, 90), sky)

    def planet():
        color = (250, 153, 78, 255) if new else (226, 84, 82, 255)
        item = put(stage, "SignalPlus" if new else "Signal", 302, (17, 14, 92, 68), color)
        masked(item, 302, [ellipse(65, 49, 34, 28, dx=-9 if pose else 0)])

    def ribbon():
        haze = Image.new("RGBA", (95, 34))
        draw = ImageDraw.Draw(haze)
        draw.polygon([(0, 24), (21, 10), (40, 15), (57, 1), (94, 26), (94, 33), (0, 33)],
                     fill=(70, 202, 209, 248))
        draw.polygon([(6, 29), (19, 22), (39, 26), (62, 13), (91, 30), (94, 33), (6, 33)],
                     fill=(23, 74, 134, 255))
        art = stage.create_pixel_layer(haze, name="Ribbon", left=36 if pose else 43, top=40,
                                       compression=C.ZIP)
        art.tagged_blocks.set_data(Tag.LAYER_ID, 303)

    for action in ((ribbon, planet) if swapped else (planet, ribbon)):
        action()
    if new:
        orbit = put(stage, "Arc", 304, (12, 12, 40, 35), (255, 220, 140, 250))
        masked(orbit, 304, [ellipse(29, 27, 7, 7)])
        beacon = doc.create_group(name="Beacon", blend_mode=Blend.NORMAL)
        masked(beacon, 305, [box(103, 13, 142, 38)], second=True)
        spark = put(beacon, "Spark", 306, (96, 8, 53, 35), (241, 215, 143, 255))
        coverage = Image.new("L", (53, 35), 0)
        d = ImageDraw.Draw(coverage)
        for x, y, radius in ((12, 8, 4), (37, 16, 3), (25, 24, 2)):
            d.rectangle((x-radius, y-1, x+radius, y+1), fill=255)
            d.rectangle((x-1, y-radius, x+1, y+radius), fill=255)
        spark.create_mask(coverage, top=8, left=96, compression=C.RLE)
        spark.mask._data.background_color = 0
    path = ROOT / (version + ".psd")
    doc._record.image_data.compression = C.RLE
    doc.save(path)
    loaded = PSDImage.open(path)
    children = loaded[1] if new else loaded[0]
    ids = [item.layer_id for item in children]
    assert ids == ([301, 303, 302, 304] if swapped else
                   ([301, 302, 303, 304] if new else [301, 302, 303]))
    if new:
        assert loaded[2][0].has_mask() and loaded[2].has_vector_mask()
        assert loaded.composite(force=True, apply_icc=False).getpixel((0, 0))[3] == 255


if __name__ == "__main__":
    ROOT.mkdir(exist_ok=True)
    for revision in ("rankA", "rankB", "rankC", "rankD", "rankPose"):
        make(revision)
