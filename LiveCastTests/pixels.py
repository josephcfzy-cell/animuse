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
    cast = decode("Cast", [11,12,20,32,48,60,61])
    solo = decode("Solo", [20,32,48])
    retake = decode("Retake", [20,32,48])
    edited = decode("Edited", [20,32,48])
    player = decode("Player", [0,8,20,36])
    # Colours of the neutral mannequin (NativeTests/MannequinFixture.swift): ink
    # for the eyes and the mouth, an accent dot on top of the head.
    eye = lambda data, j: stats(data, "5AC8FA", (90+320*j,125,230+320*j,180))
    mouth = lambda data, j: stats(data, "5AC8FA", (90+320*j,180,230+320*j,230))
    tip = lambda data, j: stats(data, "0A84FF", (10+320*j,30,310+320*j,119))
    def half(data,j):
        return b''.join(data[(y*W+320*j)*4:(y*W+320*(j+1))*4] for y in range(H))

    assert cast[11] == cast[12] == cast[60] == cast[61]
    for i,blink,talk in [(0,20,32),(1,32,20)]:
        assert eye(cast[blink],i)[0] < 260 and eye(cast[talk],i)[0] > 950
        assert mouth(cast[talk],i)[0] > 5 * mouth(cast[blink],i)[0] > 0
    assert tip(cast[48],0)[1] - tip(cast[12],0)[1] > 70
    assert tip(cast[48],1)[1] - tip(cast[12],1)[1] < -45
    for f in [20,32,48]:
        assert half(cast[f],0) == half(solo[f],0) == half(retake[f],0)
        assert half(solo[f],1) == half(cast[12],1) != half(cast[f],1)
        assert half(retake[f],1) == half(edited[f],1) != half(cast[f],1)
    assert half(retake[48],0) != half(edited[48],0)
    assert tip(edited[48],0)[1] - tip(retake[48],0)[1] < -150
    assert tip(edited[48],1)[1] - tip(cast[48],1)[1] > 100
    for j in range(2):
        assert len({half(image,j) for image in player.values()}) == 4
    print('PASS LiveCast HTML: opposite turns, independent blinks/jaw, guide mute, single retake and edited keys; a packet replayed on a fresh document. 20 decoded frames.')


if __name__ == '__main__':
    main()
