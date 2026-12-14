# RLE (PackBits) compressed 8-bit RGB layer fixture: 6x4 gradient with alpha.
import struct
def be16(v): return struct.pack('>H', v)
def be32(v): return struct.pack('>I', v)
def i32(v): return struct.pack('>i', v)
W, H = 6, 4
w, h = 6, 4
def plane(fn):
    return bytes(fn(x, y) for y in range(h) for x in range(w))
planes = [plane(lambda x, y: 20 * x), plane(lambda x, y: 40 * y), plane(lambda x, y: 255 if x % 2 else 100), plane(lambda x, y: 255 if y < 2 else 0)]
def packbits(data):
    out = bytearray(); i = 0
    while i < len(data):
        j = i
        while j + 1 < len(data) and data[j + 1] == data[i] and j - i < 127: j += 1
        if j > i:
            out.append(257 - (j - i + 1)); out.append(data[i]); i = j + 1
        else:
            k = i
            while k + 1 < len(data) and data[k + 1] != data[k] and k - i < 127: k += 1
            out.append(k - i); out.extend(data[i:k + 1]); i = k + 1
    return bytes(out)
rows = [packbits(planes[c][y * w:(y + 1) * w]) for c in range(4) for y in range(h)]
rec = i32(0) + i32(0) + i32(h) + i32(w) + be16(4)
lens = []
for c in range(4):
    n = sum(2 + len(rows[c * h + y]) for y in range(h))
    lens.append(n)
for cid, n in zip([0, 1, 2, -1], lens):
    rec += struct.pack('>h', cid) + be32(n + 2)
rec += b'8BIM' + b'norm' + bytes([255, 0, 0, 0])
nb = b'RLE'; pascal = bytes([3]) + nb
extra = be32(0) + be32(0) + pascal
rec += be32(len(extra)) + extra
layerinfo = be16(1) + rec
chan = b''
for c in range(4):
    chan += be16(1)
    for y in range(h):
        chan += be16(len(rows[c * h + y]))
    for y in range(h):
        chan += rows[c * h + y]
layerinfo += chan
section = be32(len(layerinfo)) + layerinfo + be32(0)
hdr = b'8BPS' + be16(1) + b'\0' * 6 + be16(3) + be32(H) + be32(W) + be16(8) + be16(3)
data = hdr + be32(0) + be32(0) + be32(len(section)) + section + be16(0) + b'\0' * (W * H * 3)
open('test_rle.psd', 'wb').write(data)
print('ok', len(data))
