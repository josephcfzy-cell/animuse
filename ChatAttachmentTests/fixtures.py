"""Generate deterministic media. No network, credentials or personal photos required."""
import math
from pathlib import Path
import struct
import subprocess
import sys
import wave
from PIL import Image, ImageDraw

root = Path(sys.argv[1])
actor = Image.new('RGBA', (64, 120), (0, 0, 0, 0))
draw = ImageDraw.Draw(actor)
draw.ellipse((6, 1, 55, 48), fill=(240, 38, 103, 255))
draw.rectangle((10, 40, 52, 119), fill=(240, 38, 103, 255))
draw.rectangle((37, 20, 55, 27), fill=(255, 252, 255, 255))
actor.save(root/'secret-hero.png')
Image.new('RGB', (160, 90), (22, 56, 115)).save(root/'location-2.png')
Image.new('RGB', (160, 90), (20, 145, 95)).save(root/'location-10.png')
(root/'bad.png').write_bytes(b'not an image - secret')
(root/'bad.json').write_text('{"other":"not a project"}')
(root/'link.png').symlink_to(root/'secret-hero.png')
with open(root/'large.png', 'wb') as file:
    file.truncate(33 * 1024 * 1024)
with wave.open(str(root/'original.wav'), 'wb') as file:
    file.setparams((2, 2, 48000, 0, 'NONE', 'not compressed'))
    file.writeframes(b''.join(struct.pack('<hh', int(1900 * math.sin(2 * math.pi * 330 * t / 48000)),
                                         int(1900 * math.sin(2 * math.pi * 580 * t / 48000))) for t in range(96000)))
subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-f', 'lavfi', '-i',
                'color=c=0x14915F:s=160x90:duration=1:rate=24', '-f', 'lavfi', '-i',
                'color=c=0xECBD2E:s=24x24:duration=1:rate=24', '-filter_complex_threads', '1',
                '-filter_complex', "[0:v][1:v]overlay=x='126*t':y=20", '-c:v', 'libx264',
                '-crf', '14', '-threads', '1', '-an', str(root/'private-video.mp4')], check=True)
