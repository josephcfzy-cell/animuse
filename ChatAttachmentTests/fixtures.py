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
# A synthetic asset with independent near/far feet, torso and visible arms;
# our tests inject detector observations, not a ready-made rig.
profile = Image.new('RGBA', (104, 152), (0, 0, 0, 0))
draw = ImageDraw.Draw(profile)
draw.line([(49, 87), (37, 112), (30, 139)], fill=(64, 93, 126, 255), width=17, joint='curve')
draw.ellipse((20, 135, 45, 149), fill=(63, 221, 220, 255))
draw.line([(57, 86), (62, 113), (69, 139)], fill=(107, 139, 178, 255), width=18, joint='curve')
draw.ellipse((60, 135, 85, 149), fill=(254, 202, 60, 255))
draw.line([(48, 52), (34, 65), (28, 84)], fill=(90, 48, 121, 255), width=12, joint='curve')
draw.line([(57, 51), (72, 65), (81, 58)], fill=(150, 82, 184, 255), width=12, joint='curve')
draw.polygon([(43, 43), (57, 43), (63, 60), (61, 91), (43, 91), (40, 61)], fill=(185, 102, 214, 255))
draw.ellipse((35, 13, 64, 47), fill=(227, 174, 140, 255))
draw.polygon([(60, 24), (69, 35), (60, 37)], fill=(227, 174, 140, 255))
draw.ellipse((52, 25, 56, 29), fill=(45, 33, 48, 255))
draw.polygon([(35, 28), (37, 15), (56, 11), (61, 23), (43, 24), (42, 33)], fill=(49, 39, 56, 255))
profile.save(root/'profile.png')
(root/'profile.alpha').write_bytes(profile.getchannel('A').tobytes())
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

# Picture ends after exactly 91 project ticks; audio lasts six seconds.
# A two-tick cache must not pad the loop to 92 or sample the audio tail.
subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-f', 'lavfi', '-i',
                'testsrc2=s=160x90:r=24:d=3.79', '-f', 'lavfi', '-i',
                'sine=frequency=600:sample_rate=48000:duration=6', '-c:v', 'libx264',
                '-crf', '14', '-threads', '1', '-c:a', 'aac', str(root/'odd-loop.mp4')], check=True)
