#!/usr/bin/env python3
"""A review sheet from the verified HTML path (not a native render)."""
from pathlib import Path
import sys
from PIL import Image, ImageDraw, ImageFont
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

root = Path(sys.argv[1])
source = root / 'Long-Arm.html'
_, svg, _ = render.extract(source)
frames = dict(render.frames(source, svg, 640, 360, 1, [60, 75, 90]))
card = Image.new('RGB', (1400, 465), '#10181e')
draw = ImageDraw.Draw(card)
display = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
bold = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
draw.text((30, 25), 'One action, a longer rig', font=ImageFont.truetype(bold, 34), fill='#f4f2e7')
draw.text((32, 74), 'ANIMUSE  /  PORTABLE ACTION TEST  /  2× REST BONE LENGTH  /  HTML REFERENCE', font=ImageFont.truetype(display, 14), fill='#90becb')
for col, (frame, description, subline) in enumerate([
    (60, 'Action starts', 'Eye changes to open'), (75, 'Exact cel cut', 'Reordered eyes still match'), (90, 'Retargeted end pose', 'Bone translation is scaled')
]):
    x = 30 + col * 454
    img = Image.frombytes('RGBA', (640,360), frames[frame], 'raw', 'BGRA')
    card.paste(img.resize((432, 243), Image.Resampling.LANCZOS), (x, 110))
    draw.rounded_rectangle((x,110,x+431,352), radius=7, outline='#355462', width=1)
    draw.text((x+1, 365), f'FRAME {frame:03}   /   {frame / 30:.2f} s', font=ImageFont.truetype(display, 13), fill='#7ddbc9')
    draw.text((x+1, 388), description, font=ImageFont.truetype(bold, 22), fill='#f4f2e7')
    draw.text((x+1, 422), subline, font=ImageFont.truetype(display, 15), fill='#b1c0c8')
card.save(root / 'Long-Arm-QA.png')
