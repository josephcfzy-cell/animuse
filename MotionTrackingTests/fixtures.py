"""Generate actual PNG frames, not a precomputed keyframe or mock measurement."""
from pathlib import Path
import math, struct, sys, zlib
out = Path(sys.argv[1])
def word(n): return struct.pack('>I', n)
def chunk(tag, data):
    return word(len(data)) + tag + data + word(zlib.crc32(tag + data) & 0xffffffff)
def png(w, h, pixels):
    raw = b"".join(bytes([0])+bytes(pixels[y*w:(y+1)*w]) for y in range(h))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", word(w)+word(h)+bytes([8,0,0,0,0])) +
            chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
def create(i, alt=""):
    w, h = (128,100) if alt != "resize" else (127,100)
    x, y = 32+3*i, 48+round(8*math.sin(i*.32))
    f = [29 + ((j*31 + (j//w)*11)%17) for j in range(w*h)]
    if alt != "flat":
        for cx, cy in [(x,y)] + ([(x-18,y),(x+18,y)] if alt == "ambiguous" else []):
            for v in range(-8,9):
                for u in range(-8,9):
                    val = 200 if (u*u+v*v)<44 else 32
                    if (u<0 and v<1) or (u>2 and v<-1): val = 118
                    f[(cy+v)*w+cx+u] = val + (u*19+v*37+7*u*v)%29 + i%12
                    if alt.startswith("changed"):
                        # Landmark remains at same trajectory but changes its
                        # texture instantly. Reusing the old template fails.
                        f[(cy+v)*w+cx+u] = 22 + (u*31 + v*13 + u*v*57 + 17*(v*v-u*3+v*7)) % 202 + i%7
    else: f = [32] * (w*h)
    if alt.startswith("pair"):
        for v in range(-8,9):
            for u in range(-8,9):
                val = 208 if abs(u)+abs(v) <= 7 else 40
                if u>1 and v>2: val = 136
                f[(y+4*i+v)*w+x+48-i+u] = val+(u*9-v*7+u*v)%24
    (out/(alt or f"{i:02d}")).with_suffix(".png").write_bytes(png(w,h,f))
for i in range(24): create(i)
for i in range(6,24): create(i,f"changed{i}")
create(0, "flat")
create(1, "ambiguous")
create(2, "resize")
for i in range(8): create(i,f"pair{i}")
# Optional real H.264 encode/decode round trip; the reference clock and
# measurement engine operate on the decoded pictures, never on known deltas.
import shutil, subprocess
if shutil.which("ffmpeg") and b"libx264 " in subprocess.check_output(["ffmpeg", "-hide_banner", "-encoders"]):
    movie = out/"motion-test.mp4"
    ff = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-threads", "1"]
    subprocess.run(ff+["-framerate","12","-i",str(out/"%02d.png"),"-frames:v","24",
                       "-vf","format=yuv420p","-c:v","libx264","-threads","1","-crf","24",str(movie)],check=True)
    raw = subprocess.check_output(ff+["-i",str(movie),"-f","rawvideo","-pix_fmt","gray","-threads","1","-"])
    n=128*100
    assert len(raw)==n*24
    for i in range(24):
        (out/f"h264-{i}.png").write_bytes(png(128,100,raw[n*i:n*(i+1)]))

# A rigid similarity with different missing runs per anchor. At i=5,12 the
# *visible* point takes a small detour: a solver that interpolates both points
# indiscriminately cannot reproduce this. Missing pictures contain an opaque
# moving foreground strip, never a position hint to the matcher.
def occluded(i, name, *, hide_a=False, hide_b=False, offset=0, twin=False):
    w,h = 160,100
    grey = bytearray(24 + (j*29 + (j//w)*11)%19 for j in range(w*h))
    def stamp(cx,cy,key):
        for v in range(-8,9):
            for u in range(-8,9):
                value = ((u*31 + v*13 + u*v*57 + key*(v*v - u*3 + v*7)) % 202)
                grey[(cy+v)*w+cx+u] = 24 + value + i % 7
    ax = 32+3*i+offset
    ay = 24+i+(3 if i==12 else 0)
    bx = 80+3*i
    by = 44+2*i-(3 if i==5 else 0)
    if hide_a:
        for y in range(0,60):
            grey[y*w+ax-20:y*w+ax+20] = bytes([65+i])*40
    else:
        stamp(ax,ay,17)
        if twin: stamp(ax+18,ay,17)
    if hide_b:
        for y in range(54,100):
            grey[y*w+78:y*w+158] = bytes([88-i])*80
    else: stamp(bx,by,83)
    (out/(name+".png")).write_bytes(png(w,h,grey))
for i in range(24):
    occluded(i,f"oc-{i:02d}",hide_a=i in (4,5,6,16),hide_b=i in (11,12,16))
    occluded(i,f"ref-{i:02d}")
    occluded(i,f"absent-{i:02d}",hide_a=True)
occluded(7,"wrong7",offset=12)
occluded(7,"twin7",twin=True)
occluded(8,"wrong8",offset=-9)
if not __import__("os").environ.get("MOTION_SKIP_FFMPEG") and shutil.which("ffmpeg") and b"libx264 " in subprocess.check_output(["ffmpeg","-hide_banner","-encoders"]):
    movie = out/"Occlusion.mov"
    subprocess.run(ff+["-framerate","12","-i",str(out/"oc-%02d.png"),"-frames:v","24",
                       "-vf","format=yuv420p","-c:v","libx264","-threads","1","-crf","23",str(movie)],check=True)
    raw = subprocess.check_output(ff+["-i",str(movie),"-f","rawvideo","-pix_fmt","gray","-threads","1","-"])
    n=160*100
    assert len(raw)==n*24
    for i in range(24):
        (out/f"ocmov-{i:02d}.png").write_bytes(png(160,100,raw[n*i:n*(i+1)]))

# Four independently textured features. All move by the same pixel vector.
# The final feature drifts in the second take so no rigid fit is admissible.
for i in range(8):
    for drift in (0, 1):
        w,h = 128,100
        pixels = bytearray([30])*(w*h)
        for j,(x,y) in enumerate(((32,48),(80,48),(32,20),(80,20))):
            x += 3*i
            y += round(8*math.sin(i*.32))
            x += 2*i if j == 3 and drift else 0
            for v in range(-8,9):
                for u in range(-8,9):
                    pixels[(y+v)*w+x+u] = 24+(u*31+v*13+u*v*57+(j*32+17)*(v*v-u*3+v*7))%202
        (out/f"multi-{drift}-{i}.png").write_bytes(png(w,h,pixels))

# A reproducible textured rigid plane translated exactly one pixel per exposure.
import random
rng = random.Random(1234)
plane = [rng.randrange(256) for _ in range(128 * 100)]
for i in range(4):
    pixels = [plane[y*128 + ((x-i) % 128)] for y in range(100) for x in range(128)]
    (out / ("grid-%d.png" % i)).write_bytes(png(128,100,pixels))

# The two anchors need different templates. A is six pixels from the
# left edge; B has an exact 9x9 duplicate, but not a 17x17 duplicate.
# Both travel 20 pixels, beyond the old automatic reach of 16.
rng = random.Random(50203)
stamp_a = [rng.randrange(32,240) for _ in range(9*9)]
stamp_b = [rng.randrange(32,240) for _ in range(17*17)]
for i in (0,1):
    pixels = [29]*(128*100)
    for x,y,r,stamp in ((6+20*i,24,4,stamp_a),(80+20*i,64,8,stamp_b)):
        for dy in range(-r,r+1):
            for dx in range(-r,r+1):
                pixels[128*(y+dy)+x+dx] = stamp[(r+dy)*(2*r+1)+r+dx]
    if i:
        for dy in range(-4,5):
            for dx in range(-4,5):
                pixels[128*(64+dy)+65+dx] = stamp_b[(8+dy)*17+8+dx]
    (out / ("radii-%d.png" % i)).write_bytes(png(128,100,pixels))
