"""Independent numeric witness for the appearance change fixture, no Swift or encoder."""
from pathlib import Path
import math, runpy, sys, tempfile, struct, zlib
from unittest.mock import patch

def read(path):
    data = path.read_bytes()
    assert data[12:16] == b'IHDR' and struct.unpack(">II", data[16:24]) == (128,100)
    i = data.index(b"IDAT")
    line = zlib.decompress(data[i+4:i+4+int.from_bytes(data[i-4:i],"big")])
    assert len(line) == 12900 and not any(line[::129])
    return [line[start+1:start+129] for start in range(0,len(line),129)]

def patch_at(frame, x, y):
    return b"".join(frame[i][x-8:x+9] for i in range(y-8,y+9))

def match(reference, frame, x, y):
    # Mean-centred dot products. Ignore sub-pixel refinement for exact matches.
    n = len(reference)
    ref = [v-sum(reference)/n for v in reference]
    rr = sum(a*a for a in ref)
    best = []
    for cy in range(y-16,y+17):
        for cx in range(x-16,x+17):
            values = patch_at(frame,cx,cy)
            norm2 = sum(v*v for v in values) - sum(values)**2/n
            if norm2 < 16*n:
                continue
            score = sum(a*b for a,b in zip(values,ref))/math.sqrt(norm2*rr)
            best.append((score,cx,cy))
    return max(best), best

def main():
    with tempfile.TemporaryDirectory() as folder, patch("shutil.which",return_value=None):
        sys.argv[1:] = [folder]
        runpy.run_path(str(Path(__file__).with_name("fixtures.py")))
        trajectory = [(32+3*i,48+round(8*math.sin(i*.32))) for i in range(24)]
        frames = [read(Path(folder)/(f"{i:02d}.png" if i < 6 else f"changed{i}.png")) for i in range(24)]
        original = patch_at(frames[0],*trajectory[0])
        (miss,_,_), _ = match(original,frames[6],*trajectory[5])
        assert miss < .78 and trajectory[6] == (50,56)
        scores, margins = [], []
        for i in range(24):
            if i in (0,6):
                reference = patch_at(frames[i],*trajectory[i])
                continue
            (score,x,y), candidates = match(reference,frames[i],*trajectory[i-1])
            assert (x,y) == trajectory[i] and score >= .999999
            scores.append(score)
            margins.append(score-max(s for s,a,b in candidates if abs(x-a)>3 or abs(y-b)>3))
        assert min(margins) >= .045
        print(f"24 exposures: old NCC at F12 {miss:.6f}; 2 manual picks + {len(scores)} exact matches, min NCC {min(scores):.6f}, min margin {min(margins):.6f}")
if __name__ == "__main__":
    main()
