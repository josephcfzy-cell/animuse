"""Verify synthetic capture through the product's HTML playback, not native GPU."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

ROOT = Path(sys.argv[1])
W, H = 640, 360

def decode(name, indices):
    path = ROOT / (name + '.html')
    _, svg, _ = render.extract(path)
    return dict(render.frames(path, svg, W, H, 1, indices))

def stats(raw, color, rect):
    target = bytes.fromhex(color)[::-1] + b'\xff'
    x0, y0, x1, y1 = rect
    points = [(x,y) for y in range(y0,y1) for x in range(x0,x1)
              if raw[4*(W*y+x):4*(W*y+x+1)] == target]
    if not points:
        return 0,0,0
    return len(points), sum(x for x,y in points)/len(points), sum(y for x,y in points)/len(points)

def main():
    frames = decode("Performance", [11,12,15,16,20,21,23,24,38,39,42,50,60,61])
    # Colours of the neutral mannequin (NativeTests/MannequinFixture.swift): ink
    # for the eyes and the mouth, an accent dot on top of the head. The level and
    # button dots belong to this test.
    eye = lambda f: stats(frames[f], '5AC8FA', (250,125,390,180))
    mouth = lambda f: stats(frames[f], '5AC8FA', (250,180,390,230))
    level = lambda f: stats(frames[f], '86FFB3', (500,50,570,300))
    tip = lambda f: stats(frames[f], '0A84FF', (170,30,470,119))
    assert eye(15)[0] > 950 and eye(16)[0] < 260 and eye(20)[0] < 260 and eye(21)[0] > 950, [eye(f) for f in (15,16,20,21)]
    assert eye(42)[1] - eye(12)[1] > 3, (eye(12),eye(42))
    assert mouth(24)[0] > 5 * mouth(23)[0] > 0 and mouth(39)[0] < mouth(38)[0]/5, [mouth(f) for f in (23,24,38,39)]
    assert level(23)[2]-level(24)[2] > 150 and level(39)[2]-level(38)[2] > 150
    assert tip(50)[1] - tip(12)[1] > 70 and tip(11) == tip(61) and tip(12) == tip(60)
    buttons = decode('Pad', [5,6,12,17,18,24])
    def trigger(f):
        return stats(buttons[f], 'FC668A',(70,130,140,300))[2]
    assert trigger(5) - trigger(6) > 75 and trigger(17) - trigger(18) > 75
    assert trigger(12) == trigger(24) == trigger(5)
    print('PASS Performance HTML: exact blink, jaw, gaze, Smart Bone, head angle and two action triggers at 24 fps (20 decoded frames).')


if __name__ == '__main__':
    main()
