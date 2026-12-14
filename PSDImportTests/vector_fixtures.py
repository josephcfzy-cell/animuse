"""External PSD v1 source artwork for L19. No Animuse writer or preview
pixels are used to produce either the input or the independent expected view.
Run with psd-tools 1.28, Pillow, NumPy, scipy/skimage (for composite).
"""
from pathlib import Path
from PIL import Image, ImageDraw
from psd_tools import PSDImage
from psd_tools.constants import Compression, BlendMode, Tag
from psd_tools.psd.vector import (
    Path as MaskPath, PathFillRule, InitialFillRule, ClosedPath,
    ClosedKnotLinked, ClosedKnotUnlinked,
)

ROOT = Path(__file__).parent / "Fixtures"
W, H = 160, 100


def point(x, y):
    return (y / H, x / W)


def ellipse(x, y, rx, ry, operation=1, dx=0):
    # Cubic handles define a genuine curve, not a polyline approximation.
    k = 0.5522847498307936
    a, b = k * rx, k * ry
    values = [
        ((x-a, y-ry), (x, y-ry), (x+a, y-ry)),
        ((x+rx+dx, y-b), (x+rx+dx, y), (x+rx+dx, y+b)),
        ((x+a, y+ry), (x, y+ry), (x-a, y+ry)),
        ((x-rx, y+b), (x-rx, y), (x-rx, y-b)),
    ]
    return ClosedPath([ClosedKnotLinked(*map(lambda pt: point(*pt), triple))
                       for triple in values], operation=operation)


def box(x1, y1, x2, y2, operation=1):
    return ClosedPath([ClosedKnotUnlinked(pt, pt, pt) for pt in
                       (point(x1, y1), point(x2, y1), point(x2, y2), point(x1, y2))],
                      operation=operation)


def masked(layer, key, contours, *, flags=0, second=False):
    layer.tagged_blocks.set_data(Tag.LAYER_ID, key)
    which = Tag.VECTOR_MASK_SETTING2 if second else Tag.VECTOR_MASK_SETTING1
    layer.tagged_blocks.set_data(which, version=3, flags=flags,
                                 path=MaskPath([PathFillRule(), InitialFillRule(0), *contours]))
    return layer


def create(revision):
    refreshed = revision != 'vectorA'
    doc = PSDImage.new('RGBA', (W, H), (0, 0, 0, 0))
    # Group vector, independent of any child. Signed negative handles and a
    # non-square cropped plane distinguish document-relative coordinates.
    group = masked(doc.create_group(name='Window', blend_mode=BlendMode.NORMAL), 110,
                   [box(-4, 12, 152, 86)], second=True)
    dusk = Image.new('RGBA', (144, 90))
    sky = ImageDraw.Draw(dusk)
    for y in range(90):
        color = (23+y, 60+y, 132+y) if not refreshed else (43+2*y, 36+y, 117+y)
        sky.line((0, y, 143, y), fill=(*color, 213))
    base = masked(group.create_pixel_layer(dusk, name='Sky', left=8, top=5, compression=Compression.RLE),
                  111, [ellipse(75, 49, 54, 43, dx=-15 if revision == 'vectorChanged' else 0),
                        ellipse(46, 37, 9, 9, 2), box(12, 5, 134, 83, 3)])
    pix = Image.new('L', (114, 87), 255)
    ImageDraw.Draw(pix).rectangle((0, 64, 113, 86), fill=175)
    base.create_mask(pix, top=6, left=18, compression=Compression.ZIP)
    base.mask._data.background_color = 0
    # The clipped artwork is composed before applying the base's three
    # vector contours, independent pixel mask and intrinsic transparency.
    hills = Image.new('RGBA', (144, 90))
    terrain = ImageDraw.Draw(hills)
    terrain.ellipse((61, 14, 94, 47), fill=(255, 218, 146, 255))
    terrain.polygon([(-4, 87), (10, 32), (37, 55), (67, 38), (112, 65), (143, 36), (143, 90)],
                    fill=(42, 119, 156, 225))
    terrain.polygon([(0, 75), (31, 53), (77, 72), (89, 59), (144, 40), (144, 89), (0, 89)],
                    fill=(16, 44, 77, 241))
    clip = masked(group.create_pixel_layer(hills, name='Cliff', left=8, top=5, compression=Compression.RLE),
                  112, [box(8, 6, 152, 94)], flags=4)
    clip.clipping = True
    # Unlinked source intentionally extends outside the image rectangle.
    # Two disjoint additive components exercise a non-base vector mask.
    spark = Image.new('RGBA', (48, 47), (255, 222, 168, 234))
    masked(doc.create_pixel_layer(spark, name='Orbit', left=103, top=16, compression=Compression.ZIP),
           120, [ellipse(135, 28, 7, 7), ellipse(144, 47, 4, 4)], flags=2, second=True)
    path = ROOT / (revision + '.psd')
    doc._record.image_data.compression = Compression.RLE
    doc.save(path)
    opened = PSDImage.open(path)
    assert len(opened) == 2 and len(opened[0]) == 2
    assert [p.operation for p in opened[0][0].vector_mask.paths] == [1, 2, 3]
    assert opened[0][0].mask.background_color == 0 and opened[0][1].clipping
    assert opened[0][1].vector_mask.disabled and opened[1].vector_mask.not_linked
    oracle = opened.composite(force=True, apply_icc=False)
    assert oracle.getpixel((46, 37))[3] == 0 and oracle.getpixel((135, 28))[3] == 234
    assert oracle.getpixel((75, 49))[3] == 213 and oracle.getpixel((75, 10))[3] == 0



def dual_planes():
    """Write both the combined preview (-2) and real user plane (-3).
    Cropped bounds and alpha ramps differ intentionally. Reading -2 twice
    would darken the same edge and flatten a user-editable portion.
    """
    from psd_tools.constants import ChannelID
    from psd_tools.psd.layer_and_mask import ChannelData, ChannelInfo, MaskFlags, MaskParameters
    doc = PSDImage.new('RGBA', (W, H), (0, 0, 0, 0))
    art = Image.new('RGBA', (60, 60), (44, 128, 232, 255))
    dual = masked(doc.create_pixel_layer(art, name='Separate', left=12, top=20), 200,
                  [box(22, 25, 51, 51)])
    raw = bytes((x*17 + y*7) % 256 for y in range(28) for x in range(40))
    user = Image.frombytes('L', (40, 28), raw)
    # A cropped preview and a wider true source, offset from the layer.
    dual.create_mask(user.crop((4, 2, 33, 28)), left=22, top=25, compression=Compression.RLE)
    md = dual.mask._data
    md.flags.user_mask_from_render = True
    md.background_color = md.real_background_color = 0
    md.real_left, md.real_top, md.real_right, md.real_bottom = 18, 23, 58, 51
    md.real_flags = MaskFlags(parameters_applied=True)
    plane = ChannelData(compression=Compression.ZIP)
    plane.set_data(raw, 40, 28, depth=8)
    dual._channels.append(plane)
    dual._record.channel_info.append(ChannelInfo(id=ChannelID.REAL_USER_LAYER_MASK, length=len(plane.data)+2))
    proxy = masked(doc.create_pixel_layer(art, name='Proxy', left=80, top=20), 201,
                   [box(88, 35, 130, 63)], second=True)
    proxy.create_mask(Image.new('L', (42, 28), 255), left=88, top=35)
    md = proxy.mask._data
    md.flags.user_mask_from_render = True
    md.flags.parameters_applied = True
    md.background_color = 0
    md.parameters = MaskParameters(vector_mask_density=117)
    path = ROOT / 'vectorDual.psd'
    doc._record.image_data.compression = Compression.RLE
    doc.save(path)
    check = PSDImage.open(path)
    assert check[0].mask.has_real() and check[0].mask.topil(real=True).tobytes() == raw
    assert check[0].mask.topil(real=False).size == (29, 26)
    assert check[1].mask.parameters.vector_mask_density == 117


if __name__ == '__main__':
    ROOT.mkdir(exist_ok=True)
    for version in ('vectorA', 'vectorB', 'vectorChanged'):
        create(version)
    dual_planes()
