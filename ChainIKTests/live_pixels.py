"""Measure the live target fixture after the saved Animuse project is reopened.

Node executes the player. librsvg/Cairo rasterize its output. Only the red
marker's final pixels and an independent world-coordinate reference are used;
no matrix, target list, SVG coordinates, or keys enter the measurement.
"""
from pathlib import Path
import json
import math
import re
import sys

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render


def main(root):
    page = root / 'Live-Targets.html'
    expected = json.loads((root / 'live-expected.json').read_text())
    _, svg, header = render.extract(page)
    width, height = 448, 288
    assert (header['w'], header['h']) == (width, height)
    assert header['n'] == 49 and len(expected) == 48
    red = re.compile(bytes((0x57, 0x42, 0xFF, 0xFF)))
    moments = {
        0: ('01', 'DEFAULT GRIP', 'Single live source'),
        12: ('02', 'CROSSFADE', 'Old and new grips are still moving'),
        33: ('03', 'WEIGHTED AIM', 'Eight live sources'),
        42: ('04', 'HARD CUT', 'New anchor at the exact key')
    }
    sheet = Image.new('RGB', (width*2+72, height*2+194), '#08111E')
    labels = ImageDraw.Draw(sheet)

    def font(size, weight=''):
        files = [f'/usr/share/fonts/truetype/dejavu/DejaVuSans{weight}.ttf',
                 '/System/Library/Fonts/Supplemental/Arial.ttf']
        for f in files:
            if Path(f).is_file():
                return ImageFont.truetype(f, size)
        return ImageFont.load_default()

    labels.text((24, 20), 'LIVE TARGETS  /  ANIMUSE', font=font(21, '-Bold'), fill='#DDECFA')
    labels.text((24, 54), '48 frames · 4-link rig · identical scene after save and reopen',
                font=font(15), fill='#87AEC7')
    positions = {}
    for f, raw in render.frames(page, svg, width, height, 1, range(len(expected))):
        pixels = [m.start() // 4 for m in red.finditer(raw) if m.start() % 4 == 0]
        assert 145 < len(pixels) < 230, (f, len(pixels))
        positions[f] = (sum(p % width for p in pixels) / len(pixels) + 0.5,
                        sum(p // width for p in pixels) / len(pixels) + 0.5)
        if f in moments:
            index, title, caption = moments[f]
            j = list(moments).index(f)
            x, y = 24 + j % 2 * (width+24), 88 + j // 2 * (height+52)
            frame = Image.frombytes('RGBA', (width,height), raw, 'raw', 'BGRA')
            sheet.paste(frame, (x,y))
            labels.text((x,y+height+8), f'{index}  {title}     F{f:02}', font=font(13,'-Bold'), fill='#E5F2F6')
            labels.text((x,y+height+28), caption, font=font(12), fill='#89ABBC')
    assert len(positions) == 48
    errors = [math.dist(positions[i], v) for i, v in enumerate(expected)]
    assert max(errors) < 0.65, max(errors)
    assert math.dist(positions[5], positions[6]) < 3, 'Smooth fade must start continuously'
    assert math.dist(positions[17], positions[18]) < 4, 'Smooth fade must end continuously'
    assert math.dist(positions[41], positions[42]) > 35, 'Discrete terminal switch must happen on frame 42'
    sheet.save(root/'live-contact.png')
    (root/'pixel-evidence.json').write_text(json.dumps({
        'frames':len(positions),'max_error_px':max(errors),'positions':positions
    }, indent=2), encoding='utf-8')
    print(f'PASS R04 LIVE PIXELS: {len(positions)} independent JS/raster frames, peak centroid error '
          f'{max(errors):.3f} px; continuous handoffs and hard cut at f42.')


if __name__ == '__main__':
    main(Path(sys.argv[1]))
