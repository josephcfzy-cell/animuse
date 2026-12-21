"""Inspect Animuse's actual HTML frame program with Node, librsvg and Cairo."""
from pathlib import Path
import sys
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

directory=Path(sys.argv[1])
def open_frame(name, f=0):
    html=directory/(name+'.html')
    _,svg,data=render.extract(html)
    w,h=data['w'],data['h']
    raw=dict(render.frames(html,svg,w,h,1,[f]))[f]
    # Cairo returns premultiplied BGRA. Convert to straight RGBA without
    # retaining a black matte on partial coverage/low-opacity chalk particles.
    image=Image.frombytes("RGBa",(w,h),raw,"raw","BGRa").convert("RGBA")
    image.save(directory/(name+('' if f==0 else '-%03d'%f)+'.png'))
    return image

pressure=open_frame('Brush-Pressure')
before=open_frame('Brush-Before')
panel=open_frame('Brush-Gallery')
erase=open_frame('Brush-Erase')
turn=open_frame('Brush-Turn')
def alpha(image,x,y):
    return image.getpixel((x,y))[3]
def column_height(image,x):
    return sum(1 for y in range(105) if alpha(image,x,y)>=128)
rc=(208,72,50,255)
assert column_height(pressure,50)+23 < column_height(pressure,240)
assert column_height(pressure,455)+18 < column_height(pressure,240)
assert pressure.getpixel((230,54))==rc
assert before.getpixel((240,54))==rc and alpha(panel,240,54)==0
for xy in [(221,53),(272,54),(240,31),(240,79)]:
    assert panel.getpixel(xy)==before.getpixel(xy)==rc
assert alpha(erase,196,60)==0 and alpha(erase,196,110)==0 and alpha(erase,196,149)==0
assert erase.getpixel((112,60))==(26,99,125,255)
assert erase.getpixel((112,110))==(93,40,156,255)
assert erase.getpixel((112,149))==(249,144,89,255)
assert erase.getpixel((176,149))==(249,144,89,255)
assert erase.getpixel((350,326))==(20,139,70,255)
assert alpha(turn,182,164)==0 and alpha(turn,271,253)==255
# Distinct dry textures (alpha distributions), regularly spaced silhouettes,
# the pattern's hollow centre and its exact quarter-scale samples.
def alpha_stats(y):
    return {alpha(panel,x,v) for x in range(30,480) for v in range(y-12,y+13)}
assert len(alpha_stats(165))>100 and len(alpha_stats(215))>25
for y in (121,257,302):
    assert alpha(panel,40,y)>=240
assert alpha(panel,40,350)==0
assert max(alpha(panel,x,350) for x in range(30,38))>230
print("PASS 5 decoded HTML/SVG images: pressure taper, transparent hole, stroke and fill subtraction, untouched witness, multi-density chalk and custom stamp")
moon=open_frame('Moon-Watch')
moved=open_frame('Moon-Watch',48)
end=open_frame('Moon-Watch',95)
second=open_frame('Moon-Watch',1)
assert second.tobytes()==end.tobytes(), 'loop endpoint mismatch'
assert moon.getpixel((389,114))==(255,223,152,255)
assert moon.getpixel((463,105))!=moon.getpixel((389,114))
assert moon.getpixel((210,224))==(8,19,41,255)
assert moon.getpixel((210,224))==moved.getpixel((210,224))
changed=sum(a!=b for a,b in zip(moon.tobytes()[3::4],moved.tobytes()[3::4]))
assert changed==0, 'opaque background should survive motion'
rgb=sum(a!=b for a,b in zip(moon.tobytes(),moved.tobytes()))
assert rgb>5000
print(f"PASS authored Moon-Watch loop: 4 frames, fixed cat, crescent notch, {rgb} changed channel values, symmetric loop handles")

legacy=open_frame('Freehand-Pressure')
filled=open_frame('Freehand-Filled')
def ink_width(x):
    return sum(alpha(legacy,x,y)>=127 for y in range(70,150))
sizes=[ink_width(x) for x in (60,132,226,324,399)]
assert 11<=sizes[0]<=15 and 11<=sizes[1]<=15 and 38<=sizes[2]<=42 and 16<=sizes[3]<=21 and 16<=sizes[4]<=21,sizes
assert filled.getpixel((110,209))==(69,122,252,255)
assert legacy.tobytes()[0:80]==filled.tobytes()[0:80]
print("PASS D08 OUTPUT: actual independent HTML/raster widths %s; editable square keeps opaque fill and variable edge."%sizes)

# Verify all four sampled image dabs independently, including transparent
# margins. Work in premultiplied space so 1/255 alpha stays meaningful.
im = open_frame('Brush-ImageStamp').convert('RGBa')
def stamp_pixel(x, y):
    if y < 192:
        if not 32 <= y < 160:
            return (0,0,0,0)
        sx, sy, mode = (x%256)//8, (y-32)//8, 'color' if x < 256 else 'alpha'
    elif x < 256 and 224 <= y < 352:
        sx, sy, mode = x//8, (y-224)//8, 'dark'
    elif 352 <= x < 416 and 224 <= y < 352:
        sx, sy, mode = (y-224)//4, (415-x)//4, 'color'
    else:
        return (0,0,0,0)
    a = (sx + 32*sy)%256
    r, g, b = (a if sx < 16 else 0), (a if sy >= 8 else 0), a
    if mode == 'alpha':
        return (a,0,0,a)
    if mode == 'dark':
        v = round(a - .2126*r - .7152*g - .0722*b)
        return (0,v,0,v)
    return (r,g,b,a)

peak = 0
for y in range(im.height):
    for x in range(im.width):
        observed = im.getpixel((x,y))
        goal = stamp_pixel(x,y)
        peak = max(peak, max(abs(a-b) for a,b in zip(observed,goal)))
        assert peak <= 1, (x,y,observed,goal)
print(f"PASS D10 {im.width*im.height:,} pixels: hue, mask, dark luma, 90° rotation, peak premultiplied error {peak}/255")

# The source knots at either end of these plateaux have the same opacity.
# Median avoids testing an antialiased path boundary as if it were a knot.
from statistics import median
fade = open_frame('Freehand-Opacity')
def sample_alpha(x, y):
    return median(alpha(fade, i, y) for i in range(x - 10, x + 11))
assert abs(sample_alpha(85, 110) - 92) <= 6
assert abs(sample_alpha(367, 110) - 122) <= 6
assert sample_alpha(226, 110) > 220
assert sample_alpha(85, 124) > 75 and sample_alpha(85, 136) < 6
print("PASS decoded HTML: independent pressure opacity on a fixed-width stroke")

# The same authored stroke, differing only in its RGB response. Validate
# all alpha bytes and interior colour plateaux from the decoded HTML/SVG.
drift = open_frame('Freehand-Drift')
assert drift.getchannel('A').tobytes() == fade.getchannel('A').tobytes()
for x, expected in [(85, (92, 74, 237)), (367, (138, 77, 225))]:
    observed = [median(drift.getpixel((i, 110))[ch] for i in range(x - 10, x + 11)) for ch in range(3)]
    assert all(abs(a - b) <= 6 for a, b in zip(observed, expected)), (x, observed, expected)
print("PASS decoded HTML: pressure pigment changes RGB without changing the alpha mask")
