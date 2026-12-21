"""Independent decoders and timeline check. No Swift WebP decoder or byte-pattern-only pass."""
from pathlib import Path
from zipfile import ZipFile
import hashlib
import sys
from PIL import Image, features

out, tmp = map(Path, sys.argv[1:])
assert features.check('webp')
assert not list(out.glob('*.part'))
with ZipFile(out / 'Koi.animuse-pack') as pack:
    assert pack.testzip() is None and 'project.json' in pack.namelist()

def boundary(n, scale, fps):
    return (n * 1001 * scale + fps // 2) // fps

def verify(path, pattern, count, size, fps):
    moving, total, cleared, semitransparent, last = set(), 0, 0, 0, None
    with Image.open(path) as image:
        assert image.n_frames == count and image.size == size
        assert image.info['loop'] == 0
        for i in range(count):
            image.seek(i)
            image.load()
            expected = (tmp / pattern.format(i)).read_bytes()
            decoded = image.convert('RGBA').tobytes()
            moving.add(hashlib.sha256(decoded).digest())
            assert len(decoded) == len(expected) == size[0] * size[1] * 4
            duration = image.info['duration']
            if image.format == 'GIF':
                mask = expected[3::4].translate(bytes(0 if a < 24 else 255 for a in range(256)))
                assert decoded[3::4] == mask, (path,i,'GIF disposal or transparency')
                assert duration >= 20 and duration % 10 == 0
                total += duration
                assert total == boundary(i+1, 100, fps)*10, (path,i,total)
            else:
                assert decoded == expected, (path,i,'not lossless')
                if image.format == 'WEBP':
                    assert total == image.info['timestamp']
                    total += duration
                    assert total == boundary(i+1, 1000, fps)
                else:
                    assert image.format == 'PNG' and abs(duration - 1_001_000 / fps) < 1e-8
                    total += duration
            a = decoded[3::4]
            if last is not None:
                cleared += sum(x > 0 and y == 0 for x, y in zip(last,a))
            last = a
            semitransparent += len(a) - a.count(255) - a.count(0)
        if count == 72:
            assert len(moving) == count and cleared > 1000
            assert (semitransparent == 0) == (image.format == 'GIF')
            print(f'PASS O04 {image.format}: {len(moving)} distinct frames, {total:.3f} ms, {cleared} old pixel removals, {semitransparent} semi-transparent samples.')
    return total

for ext in ['webp', 'png', 'gif']:
    verify(out / ('Koi.' + ext), 'frame-{}.rgba', 72, (384,216), 24000)
for w,h in [(1,1), (257,37), (16384,1), (33,163)]:
    verify(tmp / f'sample-{w}.webp', f'sample-{w}-{{}}.rgba', 6, (w,h), 60000)
print(f"PASS O04 output: Pillow/libwebp {features.version('webp')} independently decoded 96 exact RGBA WebP frames (incl. transparent RGB, noise, 16384x1, 1x1 and 59.94 fps); APNG all RGBA and GIF all binary alpha/timing verified on 72 frames each.")

# Every display frame is distinct. APNG uses exact rational timing; WebP
# alternates integer millisecond delays while preserving absolute boundaries.
for suffix in ('webp', 'apng'):
    with Image.open(tmp / ('high-' + suffix)) as high:
        assert high.n_frames == 120
        end = 0
        for i in range(120):
            high.seek(i)
            high.load()
            assert high.convert("RGBA").getpixel((0, 0)) == (i, 32, 0, 255)
            end += high.info['duration']
            expected = ((i+1)*1000+60)//120 if suffix == 'webp' else (i+1)*1000/120
            assert abs(end - expected) < 1e-6
        print(f'PASS {suffix}: 120 distinct frames, {end:.3f} ms; every frame boundary verified.')
