# 16-bit layered PSD and a flattened 8-bit gray PSD fixtures.
import struct
def be16(v): return struct.pack('>H', v)
def be32(v): return struct.pack('>I', v)
def i32(v): return struct.pack('>i', v)
W = H = 4
# --- 16-bit RGB, one layer 2x2 at (1,1)
w = h = 2
px16 = [0x8000, 0xFFFF, 0x0100, 0x7FFF] * 4  # r,g,b,a as 16-bit, repeated per pixel
planes = [b''.join(struct.pack('>H', px16[i]) for i in range(k, 16, 4)) for k in range(4)]
rec = i32(1) + i32(1) + i32(3) + i32(3) + be16(4)
for cid, p in zip([0, 1, 2, -1], planes):
    rec += struct.pack('>h', cid) + be32(len(p) + 2)
rec += b'8BIM' + b'norm' + bytes([255, 0, 0, 0])
nb = b'L16'; pascal = bytes([3]) + nb + b'\0'
extra = be32(0) + be32(0) + pascal
rec += be32(len(extra)) + extra
layerinfo = be16(1) + rec
for p in planes:
    layerinfo += be16(0) + p
section = be32(len(layerinfo)) + layerinfo + be32(0)
hdr = b'8BPS' + be16(1) + b'\0' * 6 + be16(4) + be32(H) + be32(W) + be16(16) + be16(3)
data = hdr + be32(0) + be32(0) + be32(len(section)) + section + be16(0) + b'\0' * (W * H * 4 * 2)
open('test16.psd', 'wb').write(data)
# --- flattened 8-bit gray with alpha, 4x4, no layer section
W2 = H2 = 4
g = bytes([10, 20, 30, 40] * H2); a = bytes([255, 128, 0, 255] * H2)
comp = be16(0) + g + a
hdr = b'8BPS' + be16(1) + b'\0' * 6 + be16(2) + be32(H2) + be32(W2) + be16(8) + be16(1)
data = hdr + be32(0) + be32(0) + be32(0) + comp
open('test_flat.psd', 'wb').write(data)
print('ok')
