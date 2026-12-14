"""Decode actual Animuse HTML frames and verify a retargeted pose and categorical art switch."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render
WIDTH, HEIGHT = 640, 360
root = Path(sys.argv[1])
hero = root / 'Long-Arm.html'
_, svg, data = render.extract(hero)
frames = dict(render.frames(hero, svg, WIDTH, HEIGHT, 1, [59, 60, 74, 75, 90, 91]))

def pixel(raw, x, y):
    n = 4 * (WIDTH * y + x)
    b,g,r,a = raw[n:n+4]
    return (r,g,b,a)

colors = [pixel(frames[i],448,154) for i in [59,60,74,75,90,91]]
assert colors == [(255,178,102,255),(118,226,207,255),(118,226,207,255),
                  (255,178,102,255),(255,178,102,255),(255,178,102,255)], colors

def tip(raw):
    points = [(x,y) for y in range(100,330) for x in range(230,420)
              if pixel(raw, x, y) == (255,233,216,255)]
    assert points
    return tuple(sum(p[k] for p in points) / len(points) for k in (0,1))

a,b,c = (tip(frames[i]) for i in (60,90,91))
assert b[1] - a[1] > 45 and a == c, (a,b,c)
print('PASS visible action exchange: exact cut frame 75, end pose moves >45 px down and releases on frame 91')

# An independent paste and an action instance now agree on every pixel,
# including all 15 pre-roll frames with a child order unlike the source.
def decode(page, width, height, indices):
    _, svg, _ = render.extract(page)
    return dict(render.frames(page, svg, width, height, 1, list(indices)))

linked = decode(hero,WIDTH,HEIGHT,range(59,92))
pasted = decode(root/'Long-Arm-Copy.html',WIDTH,HEIGHT,range(59,92))
for f in range(60,91):
    assert linked[f] == pasted[f], f
for f in (59,91):
    assert pixel(pasted[f],448,154) == (255,178,102,255), f
print('PASS 31/31 linked and independently copied Long-Arm frames are byte-identical; earlier exposure preserved')

# The profile is saved and reopened using the real project pack implementation
# before either HTML file is written. Check geometry, not just a switch index:
# the tooth, tongue and lip positions are independently chosen art probes.
from hashlib import sha256
def witness(raw):
    def at(x,y):
        i = (480*y+x)*4
        return tuple(raw[i:i+3][::-1])
    if at(289,181) == (230,101,100) and at(280,170) == (255,234,199):
        return 'open'
    if at(296,176) == (188,60,72) and at(296,180) == (248,172,121):
        return 'closed'
    if at(296,176) == (81,33,50) and at(280,170) == (248,172,121):
        return 'round'
    raise AssertionError('unrecognized mouth silhouette')

def profile(folder, name, edited):
    frames = decode(folder/(name+'.html'),480,300,[*range(59,92), *range(119,152)])
    hashes = {}
    for k in range(31):
        original = 'open' if k < 15 else 'closed' if k < 21 or k == 30 else 'round'
        after = 'round' if edited and 15 <= k < 21 else original
        assert witness(frames[60+k]) == after, (name,k,'link')
        assert witness(frames[120+k]) == original, (name,k,'copy')
        assert (frames[60+k] != frames[120+k]) == (after != original), (name,k)
        for start in (60,120):
            hashes[start+k] = sha256(frames[start+k]).digest()
    assert all(witness(frames[f]) == 'closed' for f in (59,91,119,151))
    return hashes

native = profile(root/'Profiles','Native',False)
changed = profile(root/'Profiles','NativeEdit',True)
assert [f for f in sorted(native) if native[f] != changed[f]] == list(range(75,81))
print('PASS profile: source edit changes linked f75–80 only; independent f120–150 and outside exposures unchanged')

if len(sys.argv) > 2:
    chat = Path(sys.argv[2])/'Profiles'
    for name, revised in [('Chat',False),('ChatEdit',True),('Panel',False),('PanelEdit',True),('ImportChat',False)]:
        result = profile(chat,name,revised)
        assert result == (changed if revised else native), (name,'native/AI disagreement')
        print('PASS',name,'62/62 rendered frame hashes match native placement and named mouth edits')
