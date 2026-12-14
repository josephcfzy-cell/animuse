# Generates a tiny 2-layer 8-bit RGB PSD (raw compression, 'luni' names) for the parser test.
import struct
W = H = 64
def layer(name, t, l, b, r, rgba):
    return (name, t, l, b, r, rgba)
def solid(w, h, r, g, b, a=255):
    return bytes([r, g, b, a] * (w * h))
layers = [layer("Body", 8, 8, 56, 56, solid(48, 48, 255, 159, 10)), layer("Head", 0, 20, 20, 44, solid(24, 20, 255, 214, 10, 128))]
recs = b''
for (name, t, l, b, r, rgba) in layers:
    w = r - l; h = b - t
    chans = [(0, w*h), (1, w*h), (2, w*h), (-1, w*h)]
    recs += struct.pack('>iiii', t, l, b, r) + struct.pack('>H', len(chans))
    for cid, ln in chans:
        recs += struct.pack('>hI', cid, ln + 2)
    recs += b'8BIM' + b'norm' + bytes([255, 0, 0, 0])
    nb = name.encode('utf-8'); pascal = bytes([len(nb)]) + nb
    pascal += b'\0' * ((4 - len(pascal) % 4) % 4)
    luni = struct.pack('>I', len(name)) + name.encode('utf-16-be')
    if len(luni) % 2: luni += b'\0'
    extra = struct.pack('>I', 0) + struct.pack('>I', 0) + pascal + b'8BIM' + b'luni' + struct.pack('>I', len(luni)) + luni
    recs += struct.pack('>I', len(extra)) + extra
layerinfo = struct.pack('>h', len(layers)) + recs
chan = b''
for (name, t, l, b, r, rgba) in layers:
    for k in range(4):
        chan += struct.pack('>H', 0) + bytes(rgba[k::4])
section = struct.pack('>I', len(layerinfo) + len(chan)) + layerinfo + chan + struct.pack('>I', 0)
hdr = b'8BPS' + struct.pack('>H', 1) + b'\0' * 6 + struct.pack('>HIIHH', 3, H, W, 8, 3)
data = hdr + struct.pack('>I', 0) + struct.pack('>I', 0) + struct.pack('>I', len(section)) + section + struct.pack('>H', 0) + b'\0' * (W * H * 3)
open('test.psd', 'wb').write(data)
print('wrote', len(data))
