"""Independent PSD v1/ZIP reader; optional psd-tools recomposition including groups.
Run via run.sh. Set PSD_EXTERNAL=1 with psd-tools, numpy and Pillow installed to
also compare every pixel of the real merged image to a fresh layer composite.
"""
import io
import os
from pathlib import Path
import struct
import sys
import zipfile

root = Path(sys.argv[1])
external = os.getenv("PSD_EXTERNAL") == "1"
if external:
    import numpy as np
    from psd_tools import PSDImage
    import psd_tools

class Cursor:
    def __init__(self, data):
        self.f = io.BytesIO(data)
    def take(self, size):
        b = self.f.read(size)
        assert len(b) == size
        return b
    def num(self, fmt):
        return struct.unpack(">"+fmt, self.take(struct.calcsize(">"+fmt)))[0]
    def u32(self):
        return self.num("I")
    def block(self):
        return self.take(self.u32())
    def ended(self):
        return self.f.tell() == self.f.getbuffer().nbytes

def planes(b, depth):
    if depth == 16:
        assert b[::2] == b[1::2], "8 to 16 bit range extension"
        return b[::2]
    return b

ids = None
total = 0
peak = 0
def check(blob, frame, depth):
    global ids, total, peak
    c = Cursor(blob)
    assert c.take(12) == b"8BPS\x00\x01" + b"\0"*6
    assert struct.unpack(">HIIHH",c.take(14)) == (4,96,160,depth,3)
    assert not c.block() and not c.block()
    section = Cursor(c.block())
    layerdata = section.block()
    assert not section.block()
    if depth == 16:
        assert not layerdata
        assert section.take(8) == b"8BIMLr16"
        layerdata = section.block()
        assert not any(section.take((-len(layerdata)) % 4))
    assert section.ended()
    table = Cursor(layerdata)
    assert table.num("h") == -10, "merged transparency"
    records = []
    for _ in range(10):
        y,x,ym,xm = struct.unpack(">iiii",table.take(16))
        assert table.num("H") == 4
        controls = [struct.unpack(">hI",table.take(6)) for _ in range(4)]
        assert [cid for cid,size in controls] == [0,1,2,-1]
        assert table.take(4) == b"8BIM"
        blend = table.take(4)
        opacity, clipping, flags, _ = table.take(4)
        assert opacity == 255 and not clipping
        extra = Cursor(table.block())
        assert not extra.block() and not extra.block()
        n = extra.num("B")
        extra.take(n + (-(n+1)) % 4)
        tags = {}
        while not extra.ended():
            assert extra.take(4) == b"8BIM"
            k = extra.take(4)
            tags[k] = extra.block()
        title = tags[b"luni"]
        name = title[4:].decode("utf-16be")
        assert int.from_bytes(title[:4],"big")*2 == len(title)-4
        rec = dict(id=int.from_bytes(tags[b"lyid"],"big"), controls=controls, name=name,
                   kind=int.from_bytes(tags.get(b"lsct",b"")[:4],"big"),
                   visible=not bool(flags & 2), box=(x,y,xm,ym), blend=blend)
        records.append(rec)
    order = [r['id'] for r in records]
    assert len(set(order)) == 10 and min(order) > 0
    if ids is None:
        ids = order
    assert order == ids
    assert [r['kind'] for r in records] == [0,0,3,3,0,0,1,1,0,0]
    assert [r['name'] for r in records] == ["半透明金","光","","","同名","同名","瞬间","纸鸢 🪁","星","手动隐藏"]
    assert records[8]["blend"] == b"scrn"
    for r in records:
        x,y,xm,ym = r['box']
        data = {}
        for cid,size in r["controls"]:
            assert table.num("H") == 0, "channel compression"
            channel = planes(table.take(size-2),depth)
            assert len(channel) == (xm-x)*(ym-y)
            data[cid] = channel
        r["samples"] = data
    assert table.ended()
    active = records[4 if frame < 4 else 5]
    inactive = records[5 if frame < 4 else 4]
    assert active["visible"] and not inactive["visible"]
    assert not records[9]["visible"]
    for r in (inactive,records[9]):
        assert r['box'] == (0,0,1,1)
        assert all(channel == b"\x00" for channel in r["samples"].values())
    rgb = (255,0,0) if frame < 4 else (0,0,255)
    expected_x = 16 + frame*8
    assert active["box"] == (expected_x,16,expected_x+24,32), (frame,active["box"])
    for value, channel in zip((*rgb,255),active["samples"].values()):
        assert channel == bytes([value])*(24*16)
    amber = records[0]
    assert amber["box"] == (9+3*frame,60,33+3*frame,76)
    assert set(amber["samples"][-1]) == {128}
    assert set(amber["samples"][0]) == {255}
    assert min(amber["samples"][1]) >= 202
    assert set(amber["samples"][2]) == {0}
    assert c.num("H") == 0
    merged = [planes(c.take(160*96*(depth//8)),depth) for _ in range(4)]
    assert c.ended()
    def pixel(x,y):
        return tuple(channel[y*160+x] for channel in merged)
    assert pixel(0,0) == (255,255,255,0)
    assert pixel(expected_x+4,23) == (*rgb,255)
    assert pixel(12+frame*3,64)[3] == 128
    assert pixel(128,73)[3] == 0
    if external:
        doc = PSDImage.open(io.BytesIO(blob))
        assert doc.depth == depth and doc.size == (160,96) and len(doc) == 5
        assert doc[2].is_group() and doc[2].name == "纸鸢 🪁"
        assert doc[2][0].is_group() and doc[2][0].name == "瞬间" and len(doc[2][0]) == 2
        assert doc[2][0][0].layer_id == ids[4] and doc[2][0][1].layer_id == ids[5]
        assert doc[2][0][0].visible == (frame<4)
        assert doc[2][0][1].visible == (frame>=4)
        def premul(im):
            pixels = np.asarray(im.convert("RGBA"),dtype=np.int32).copy()
            pixels[:,:,:3] = (pixels[:,:,:3]*pixels[:,:,3:4]+127)//255
            return pixels
        image = premul(doc.topil())
        other = premul(doc.composite(force=True,apply_icc=False))
        diff = int(np.abs(image-other).max())
        assert diff <= 2, (frame,depth,diff)
        peak = max(peak,diff)
    total += 1

with zipfile.ZipFile(root/"Wind.animuse-pack") as z:
    assert z.testzip() is None and z.namelist() == ["project.json"]
for name,frames,depth in [("all8.zip",range(8),8),("range16.zip",range(2,6),16),("one.zip",[4],8)]:
    with zipfile.ZipFile(root/name) as z:
        assert z.testzip() is None and z.namelist() == [f"frame_{i:05d}.psd" for i in frames]
        for i,file in zip(frames,z.namelist()):
            check(z.read(file),i,depth)
for name,i,depth in [("still.psd",4,8),("last.psd",7,16)]:
    check((root/name).read_bytes(),i,depth)
assert total == 15
print(f"PASS independent PSD/ZIP: {total} images, 150 records, 600 raw layer planes, 60 merged planes, 10 stable IDs, full/range/single/one-frame ZIP")
if external:
    print(f"PASS psd-tools {psd_tools.__version__}: merged vs forced recomposition, {total*160*96} pixels, peak premultiplied RGBA difference {peak}/255")
